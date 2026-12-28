import ./tab_tree_ops
import std/[options, sequtils, tables]

import ../types/[core, model]
import ../policy/entity_store
import ../state/[id_gen, queries, values]

import ./[focus_ops, group_ops, recent_windows_ops, tag_ops]

## Window and column lifecycle. Closing a window touches arrays, tags, columns,
## and histories, so every one of those updates happens here in one pass.

proc addColumn*(model: var PolicyModel, outputId: OutputId): ColumnId =
  result = model.allocateColumnId()
  model.columns[result] =
    ColumnData(id: result, homeOutput: outputId, preferredOutput: outputId)
  model.columnOrder.add(result)

proc addWindow*(
    model: var PolicyModel,
    homeOutput: OutputId,
    capabilities: WindowCapabilities,
    constraints: SizeConstraints,
): WindowId =
  let output = model.output(homeOutput)
  if output.isNone:
    fail("window home output does not exist")
  let activeView = model.view(output.get().activeView)
  if activeView.isNone:
    fail("window home output has no active view")
  result = model.allocateWindowId()
  let column = model.addColumn(homeOutput)
  model.windows[result] = WindowData(
    id: result,
    homeOutput: homeOutput,
    preferredOutput: homeOutput,
    column: column,
    heightScale: scaleOne,
    tileWeight: scaleOne,
    capabilities: capabilities,
    constraints: constraints,
  )
  model.windowTags[result] = model.viewTagIds(activeView.get().id)
  model.windowOrder.add(result)
  model.columns[column].windows.add(result)
  if activeView.get().layout in {LayoutMode.scroller, LayoutMode.verticalScroller}:
    let focused = output.get().focusedWindow
    if focused in model.windows and not model.windows[focused].floating:
      let anchor = model.windows[focused].column
      let index = model.columnOrder.find(anchor)
      if index >= 0:
        model.columnOrder.setLen(model.columnOrder.len - 1)
        model.columnOrder.insert(column, index + 1)
        let view = activeView.get().id
        model.views[view].openedColumn = column
        model.views[view].openingFocus = focused
        model.views[view].openingOffset = model.views[view].viewportOffset
        model.views[view].openingOffsetY = model.views[view].viewportOffsetY

proc familyFocusFallback(
    model: PolicyModel, outputId: OutputId, closing, parent: WindowId
): WindowId =
  ## Where focus goes when a dialog closes: the most recently used dialog still
  ## open on the same window, then the window it belongs to, then that window's
  ## own parent. Nothing outside the family is eligible here, because a dialog
  ## closing must not pull focus off whatever else the operator left open.
  if parent notin model.windows:
    return nullWindowId
  let eligible = model.eligibleWindows(outputId)
  proc showing(candidate: WindowId): bool =
    ## A dialog hidden by something above it in its family is not a place to
    ## put focus: choosing it would leave the operator typing into a window
    ## the projection is not drawing.
    var ancestor = model.windows[candidate].parent
    var depth = 0
    while ancestor in model.windows and depth < maxFamilyDepth:
      if model.windows[ancestor].minimized or ancestor notin eligible:
        return false
      ancestor = model.windows[ancestor].parent
      inc depth
    true

  proc usable(candidate: WindowId): bool =
    candidate != closing and candidate in model.windows and candidate in eligible and
      not model.windows[candidate].minimized and
      model.windows[candidate].capabilities.focusable and
      model.windows[candidate].homeOutput == outputId and candidate.showing()

  let history = model.outputs[outputId].focusHistory
  for index in countdown(history.high, 0):
    let candidate = history[index]
    if candidate.usable() and model.windows[candidate].parent == parent and
        model.windows[candidate].kind == WindowKind.dialog:
      return candidate
  var ancestor = parent
  var depth = 0
  while ancestor in model.windows and depth < maxFamilyDepth:
    if ancestor.usable():
      return ancestor
    ancestor = model.windows[ancestor].parent
    inc depth
  nullWindowId

proc removeWindow*(model: var PolicyModel, id: WindowId) =
  if id notin model.windows:
    return
  model.forgetTabWindow(id)
  let column = model.windows[id].column
  # Read before the relations below are unpicked.
  let closingParent = model.windows[id].parent
  let closingKind = model.windows[id].kind
  model.scratchpadOrder.keepItIf(it != id)
  model.scratchpadRestore.del(id)
  if model.visibleScratchpad == id:
    model.visibleScratchpad = nullWindowId
  var removedSlots: seq[ScratchpadSlotId]
  for slot, windowId in model.namedScratchpads.pairs:
    if windowId == id:
      removedSlots.add(slot)
  for slot in removedSlots:
    model.namedScratchpads.del(slot)
  model.forgetGroupMembership(id)
  for windowId in model.windowOrder:
    if windowId != id and model.windows[windowId].parent == id:
      model.windows[windowId].parent = nullWindowId
  # A dialog hands focus back inside its own family first. Only when the family
  # has nothing left does the ordinary column fallback below decide.
  if closingKind == WindowKind.dialog and closingParent != nullWindowId:
    for outputId in model.outputOrder:
      if model.outputs[outputId].focusedWindow != id:
        continue
      let heir = model.familyFocusFallback(outputId, id, closingParent)
      if heir != nullWindowId:
        # `setFocus` makes its output active. Closing a dialog on a monitor the
        # operator is not looking at must leave that alone: the output keeps
        # its own focus record, and the active one stays where it was.
        let active = model.activeOutput
        model.setFocus(outputId, heir)
        # Assigned rather than routed through `setActiveOutput`, which lives in
        # the sibling output entity module; this is the entity layer, the value
        # was read from the model a line ago, and it is checked before use.
        if active in model.outputs:
          model.activeOutput = active

  # Closing the freshly opened column returns to its opening context. Other
  # removals leave a surviving focused column anchored by the next projection.
  for outputId in model.outputOrder:
    let view = model.outputs[outputId].activeView
    if model.outputs[outputId].focusedWindow == id and view in model.views:
      let previous = model.views[view].openingFocus
      if model.columns[column].windows.len == 1 and
          model.views[view].openedColumn == column and previous in model.windows and
          previous != id and model.windows[previous].homeOutput == outputId and
          not model.windows[previous].minimized and
          model.windows[previous].capabilities.focusable and
          previous in model.eligibleWindows(outputId):
        model.views[view].viewportOffset = model.views[view].openingOffset
        model.views[view].viewportOffsetY = model.views[view].openingOffsetY
        model.views[view].camera = CameraAnchor()
        model.views[view].cameraY = CameraAnchor()
        model.setFocus(outputId, previous)
    if model.outputs[outputId].focusedWindow == id and view in model.views and
        model.views[view].layout in {LayoutMode.scroller, LayoutMode.verticalScroller}:
      let columns = model.visibleColumnIds(outputId)
      let index = columns.find(column)
      var candidates: seq[ColumnId]
      if index >= 0:
        candidates.add(column)
        if index + 1 < columns.len:
          candidates.add(columns[index + 1])
        if index > 0:
          candidates.add(columns[index - 1])
      for candidate in candidates:
        var selected = nullWindowId
        let eligible = model
          .columnWindows(candidate, model.eligibleWindows(outputId))
          .filterIt(not model.windows[it].minimized)
        for i in countdown(model.outputs[outputId].focusHistory.high, 0):
          let remembered = model.outputs[outputId].focusHistory[i]
          if remembered != id and remembered in eligible and
              model.windows[remembered].capabilities.focusable:
            selected = remembered
            break
        if selected == nullWindowId:
          for window in eligible:
            if window != id and model.windows[window].capabilities.focusable:
              selected = window
              break
        if selected != nullWindowId:
          model.setFocus(outputId, selected)
          break
    if view in model.views and (
      model.views[view].openingFocus == id or model.views[view].openedColumn == column
    ):
      model.views[view].openedColumn = nullColumnId
      model.views[view].openingFocus = nullWindowId
  model.forgetRecentWindow(id)
  model.windows.del(id)
  model.windowTags.del(id)
  model.windowOrder.keepItIf(it != id)
  model.minimizedOrder.keepItIf(it != id)
  if column in model.columns:
    model.columns[column].windows.keepItIf(it != id)
    if model.columns[column].windows.len == 0:
      model.columns.del(column)
      model.columnOrder.keepItIf(it != column)
  for outputId in model.outputOrder:
    if model.outputs[outputId].focusedWindow == id:
      model.outputs[outputId].focusedWindow = nullWindowId
    model.outputs[outputId].focusHistory.keepItIf(it != id)
  for outputId in model.affinityOrder:
    if model.affinities[outputId].focusedWindow == id:
      model.affinities[outputId].focusedWindow = nullWindowId
  discard model.pruneDynamicWorkspaces()

proc updateWindowFacts*(
    model: var PolicyModel,
    id: WindowId,
    capabilities: WindowCapabilities,
    constraints: SizeConstraints,
) =
  if id notin model.windows:
    fail("window does not exist")
  model.windows[id].capabilities = capabilities
  model.windows[id].constraints = constraints

proc clearWindowFloating*(model: var PolicyModel, windowId: WindowId) =
  ## Tiling a window drops both the rectangle it floated at and the rule that
  ## produced it. Keeping the rule would re-derive a position for a window that
  ## no longer has one.
  if windowId notin model.windows:
    return
  model.windows[windowId].floating = false
  model.windows[windowId].floatingGeometry = Rect()
  model.windows[windowId].floatingIntent = FloatingIntent.automatic

proc keepFloatingInside*(model: var PolicyModel, windowId: WindowId) =
  ## A floating window that its output no longer contains goes to the middle.
  let window = model.windows[windowId]
  let bounds = model.outputs[window.homeOutput].bounds
  if window.floating and not bounds.contains(window.floatingGeometry):
    model.windows[windowId].floatingGeometry = centeredGeometry(
      bounds, window.constraints, window.floatingGeometry.width,
      window.floatingGeometry.height,
    )

proc setWindowTransientGeometry*(
    model: var PolicyModel, windowId: WindowId, geometry: Rect
) =
  ## Place a dialog against its parent, honouring a position the operator has
  ## already chosen. A pinned dialog still adopts the size this admission asks
  ## for, which is the part the client owns.
  if windowId notin model.windows:
    return
  if model.windows[windowId].floatingIntent == FloatingIntent.automatic:
    model.windows[windowId].floatingGeometry = geometry
  else:
    model.windows[windowId].floatingGeometry.width = geometry.width
    model.windows[windowId].floatingGeometry.height = geometry.height

proc setWindowOriginTags*(
    model: var PolicyModel, windowId: WindowId, tags: seq[TagId]
) =
  ## The one place launch-origin membership is written. A launch inherits the
  ## source's tags outright rather than merging: it opens where that window
  ## lives, not wherever the operator happens to be looking.
  if windowId notin model.windows or tags.len == 0:
    return
  model.windowTags[windowId] = tags

proc setWindowRelation*(
    model: var PolicyModel, id: WindowId, kind: WindowKind, parent: WindowId
) =
  if id notin model.windows or parent == id or
      (parent != nullWindowId and parent notin model.windows):
    fail("window relation is invalid")
  var ancestor = parent
  while ancestor != nullWindowId:
    if ancestor == id:
      fail("window parent relation is cyclic")
    ancestor = model.windows[ancestor].parent
  model.windows[id].kind = kind
  model.windows[id].parent = parent

proc setWindowPresentation*(
    model: var PolicyModel, id: WindowId, fullscreen, maximized, minimized: bool
) =
  if id notin model.windows or (fullscreen and maximized) or
      (minimized and (fullscreen or maximized)):
    fail("window presentation state is invalid")
  if fullscreen and not model.windows[id].capabilities.fullscreenable:
    fail("window lacks fullscreen capability")
  let wasMinimized = model.windows[id].minimized
  model.windows[id].fullscreen = fullscreen
  model.windows[id].maximized = maximized
  model.windows[id].minimized = minimized
  if minimized != wasMinimized:
    model.minimizedOrder.keepItIf(it != id)
    if minimized:
      model.minimizedOrder.add(id)
      if model.minimizedOrder.len > maxMinimizedHistory:
        model.minimizedOrder.delete(0)
  if minimized:
    for outputId in model.outputOrder:
      if model.outputs[outputId].focusedWindow == id:
        model.outputs[outputId].focusedWindow = nullWindowId

proc setColumnFullWidth*(model: var PolicyModel, id: ColumnId, enabled: bool) =
  if id notin model.columns:
    fail("column does not exist")
  model.columns[id].fullWidth = enabled

proc setColumnWidthExtent*(model: var PolicyModel, id: ColumnId, extent: LayoutExtent) =
  ## The one bounded setter for a column width, of either kind. `automatic`
  ## returns the column to the configured default, which is what a reload and
  ## a checkpoint restore need.
  if id notin model.columns:
    fail("column does not exist")
  if not extent.isBoundedExtent():
    fail("column width is outside Hagia's bounds")
  model.columns[id].width = extent

proc setColumnWidthScale*(model: var PolicyModel, id: ColumnId, scale: Scale) =
  ## Set a column width as a proportion. Stepping and centring are always
  ## proportional, so they come through here rather than building an extent.
  if id notin model.columns:
    fail("column does not exist")
  if scale != autoScale and uint32(scale) < uint32(minimumScale):
    fail("column scale is too small")
  if uint32(scale) > uint32(maximumScale):
    fail("column scale is too large")
  model.setColumnWidthExtent(
    id,
    if scale == autoScale:
      automaticExtent
    else:
      proportionExtent(scale),
  )

proc setWindowHeightScale*(model: var PolicyModel, id: WindowId, scale: Scale) =
  if id notin model.windows:
    fail("window does not exist")
  if uint32(scale) < uint32(minimumScale):
    fail("window scale is too small")
  model.windows[id].heightScale = scale

proc setWindowTileWeight*(model: var PolicyModel, id: WindowId, weight: Scale) =
  if id notin model.windows:
    fail("window does not exist")
  if uint32(weight) notin uint32(minTileWeight) .. uint32(maxTileWeight):
    fail("window tile weight is outside its bounds")
  model.windows[id].tileWeight = weight

proc setFloatingGeometry*(
    model: var PolicyModel, outputId: OutputId, windowId: WindowId, geometry: Rect
) =
  if outputId notin model.outputs or windowId notin model.windows:
    fail("floating interaction target does not exist")
  if model.windows[windowId].homeOutput != outputId or
      not model.outputs[outputId].bounds.contains(geometry):
    fail("floating interaction geometry is outside its output")
  if not model.windows[windowId].capabilities.movable and
      not model.windows[windowId].capabilities.resizable:
    fail("floating interaction target is immutable")
  model.windows[windowId].floating = true
  model.windows[windowId].floatingGeometry = geometry
  model.windows[windowId].floatingIntent = FloatingIntent.manual
  if model.windows[windowId].capabilities.focusable:
    model.setFocus(outputId, windowId)

proc moveWindowToColumn*(
    model: var PolicyModel, windowId: WindowId, columnId: ColumnId
) =
  if windowId notin model.windows or columnId notin model.columns:
    fail("window or column does not exist")
  let source = model.windows[windowId].column
  if source == columnId:
    return
  if model.windows[windowId].homeOutput != model.columns[columnId].homeOutput:
    fail("column belongs to a different output")
  model.columns[source].windows.keepItIf(it != windowId)
  model.columns[columnId].windows.add(windowId)
  model.windows[windowId].column = columnId
  if model.columns[source].windows.len == 0:
    model.columns.del(source)
    model.columnOrder.keepItIf(it != source)

proc moveWindowToScratchpad*(model: var PolicyModel, windowId: WindowId) =
  if windowId notin model.windows:
    fail("scratchpad window does not exist")
  if windowId notin model.scratchpadRestore:
    if model.scratchpadOrder.len >= maxScratchpads:
      fail("scratchpad capacity is exhausted")
    let window = model.windows[windowId]
    model.scratchpadRestore[windowId] = ScratchpadRestoreData(
      tags: model.windowTagIds(windowId),
      output: window.homeOutput,
      floating: window.floating,
      floatingGeometry: window.floatingGeometry,
      floatingIntent: window.floatingIntent,
      fullscreen: window.fullscreen,
      maximized: window.maximized,
      minimized: window.minimized,
    )
    model.scratchpadOrder.add(windowId)
  let tagId = model.ensureScratchpadTag()
  model.windowTags[windowId] = @[tagId]
  model.minimizedOrder.keepItIf(it != windowId)
  model.windows[windowId].fullscreen = false
  model.windows[windowId].maximized = false
  model.windows[windowId].minimized = false
  model.windows[windowId].floating = true
  let bounds = model.outputs[model.windows[windowId].homeOutput].bounds
  let (scratchWidth, scratchHeight) = bounds.placementSize(
    model.settings.scratchpadWidthPercent, model.settings.scratchpadHeightPercent
  )
  model.windows[windowId].floatingGeometry = centeredGeometry(
    bounds, model.windows[windowId].constraints, scratchWidth, scratchHeight
  )
  model.windows[windowId].floatingIntent = FloatingIntent.manual
  if model.visibleScratchpad == windowId:
    model.visibleScratchpad = nullWindowId
  for outputId in model.outputOrder:
    if model.outputs[outputId].focusedWindow == windowId:
      model.outputs[outputId].focusedWindow = nullWindowId

proc assignNamedScratchpad*(
    model: var PolicyModel, slot: ScratchpadSlotId, windowId: WindowId
) =
  if slot == nullScratchpadSlotId or windowId notin model.scratchpadRestore:
    fail("named scratchpad relation is invalid")
  model.namedScratchpads[slot] = windowId
