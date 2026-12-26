import std/[sets, tables]

import ../types/[core, model]
import ../policy/entity_store
import ./[queries, values]
import ../entities/tab_tree_ops
import ../types/tab_tree

## Model lifecycle: construction, defensive copying for a candidate, and the
## invariant check every state transition must leave satisfied.

proc initPolicyModel*(): PolicyModel =
  PolicyModel(settings: defaultPolicySettings)

proc clone*(model: PolicyModel): PolicyModel =
  result.overview = model.overview
  result.recentWindows = model.recentWindows
  result.recentWindows.candidates = @(model.recentWindows.candidates)
  result.recentWindows.owners = @(model.recentWindows.owners)
  result.recentFocus = @(model.recentFocus)
  for view, tree in model.tabTrees.pairs:
    result.tabTrees[view] = tree.cloneTabTree()
  result.settings = model.settings
  result.settings.layoutCycle = @(model.settings.layoutCycle)
  result.activeOutput = model.activeOutput
  result.counters = model.counters
  result.visibleScratchpad = model.visibleScratchpad
  result.scratchpadTag = model.scratchpadTag
  for id in model.windowOrder:
    result.windowOrder.add(id)
    result.windows[id] = model.windows[id]
  for id in model.minimizedOrder:
    result.minimizedOrder.add(id)
  for id in model.scratchpadOrder:
    result.scratchpadOrder.add(id)
  for id, restore in model.scratchpadRestore.pairs:
    result.scratchpadRestore[id] = restore
    result.scratchpadRestore[id].tags = @(restore.tags)
  for slot, id in model.namedScratchpads.pairs:
    result.namedScratchpads[slot] = id
  for id, group in model.groups.pairs:
    result.groups[id] = group
    result.groups[id].windows = @(group.windows)
  for id, groupId in model.groupOfWindow.pairs:
    result.groupOfWindow[id] = groupId
  for id in model.columnOrder:
    var column = model.columns[id]
    column.windows = @[]
    for windowId in model.columns[id].windows:
      column.windows.add(windowId)
    result.columnOrder.add(id)
    result.columns[id] = column
  for id, view in model.views.pairs:
    result.views[id] = view
  for id, tag in model.tags.pairs:
    result.tags[id] = tag
  for id, tags in model.windowTags.pairs:
    result.windowTags[id] = @tags
  for id, tags in model.viewTags.pairs:
    result.viewTags[id] = @tags
  for id in model.outputOrder:
    var output = model.outputs[id]
    output.views = @[]
    output.focusHistory = @[]
    for viewId in model.outputs[id].views:
      output.views.add(viewId)
    for windowId in model.outputs[id].focusHistory:
      output.focusHistory.add(windowId)
    result.outputOrder.add(id)
    result.outputs[id] = output
  for id in model.affinityOrder:
    var affinity = model.affinities[id]
    affinity.views = @[]
    for viewId in model.affinities[id].views:
      affinity.views.add(viewId)
    result.affinityOrder.add(id)
    result.affinities[id] = affinity

proc transposedForVerticalScroller*(
    model: PolicyModel, outputId: OutputId
): PolicyModel =
  ## The model a vertical scroller is really laying out.
  ##
  ## A vertical scroller is the horizontal one seen from ninety degrees away,
  ## so rather than a second implementation it turns the output on its side
  ## and runs the same machine. Anything that reasons about the strip -- the
  ## projection that draws it, an action that asks what is on screen -- has to
  ## start from this same view of it, or one of them is reasoning about a
  ## strip that is not the one in front of the operator.
  result = model.clone()
  let struts = model.settings.struts
  result.settings.struts = LayoutStruts(
    left: struts.top, right: struts.bottom, top: struts.left, bottom: struts.right
  )
  result.outputs[outputId].bounds = result.outputs[outputId].bounds.transpose()
  # The vertical scroller scrolls along y, so it reads and seeds the y camera.
  # The transpose maps y onto the horizontal machinery, so the y offset goes
  # where that machinery will look for it.
  let cameraView = result.outputs[outputId].activeView
  if cameraView in result.views:
    result.views[cameraView].viewportOffset = result.views[cameraView].viewportOffsetY
    result.views[cameraView].camera = result.views[cameraView].cameraY
  # Likewise the along-axis default: the machine reads it as a column width,
  # and along this axis a column width is a row height. A fixed extent is
  # axis-agnostic pixels, so an inherited `fixed 720` column default means 720
  # pixels tall here; stating a `default-row-height` is the way out of that.
  result.settings.defaultColumnWidth =
    if model.settings.defaultRowHeight.kind == LayoutExtentKind.automatic:
      model.settings.defaultColumnWidth
    else:
      model.settings.defaultRowHeight
  for windowId in result.windowOrder:
    if result.windows[windowId].homeOutput != outputId:
      continue
    let constraints = result.windows[windowId].constraints
    result.windows[windowId].constraints = SizeConstraints(
      minWidth: constraints.minHeight,
      minHeight: constraints.minWidth,
      maxWidth: constraints.maxHeight,
      maxHeight: constraints.maxWidth,
    )
    result.windows[windowId].floatingGeometry =
      result.windows[windowId].floatingGeometry.transpose()

proc validate*(model: PolicyModel) =
  var tabNodeCount = 0
  for view, tree in model.tabTrees.pairs:
    if view notin model.views:
      fail("tab tree view is missing")
    tabNodeCount += tree.nodes.len
    if tabNodeCount > maxTabTreeNodes:
      fail("global tab tree capacity exhausted")
    tree.validateTabTree()
    for node in tree.nodes:
      for window in node.windows:
        if window notin model.windows:
          fail("tab member is missing")
  if model.settings.viewCount < 1 or model.settings.viewCount > 9 or
      model.settings.outerGap < 0 or model.settings.innerGap < 0 or
      model.settings.viewportOffset < 0 or model.settings.layoutCycle.len == 0 or
      model.settings.layoutCycle.len > ord(high(LayoutMode)) + 1:
    fail("policy settings are invalid")
  if model.settings.gaps < 0 or model.settings.gaps > maxGap:
    fail("policy gaps or struts exceed bounds")
  # A strut may be negative: that is how a layout asks for gaps between tiles
  # without one at each screen edge. `layoutWorkArea` is what keeps the grown
  # area honest, and refuses one that has outgrown the coordinates.
  for strut in [
    model.settings.struts.left, model.settings.struts.right, model.settings.struts.top,
    model.settings.struts.bottom,
  ]:
    if strut < -maxGap or strut > maxGap:
      fail("policy gaps or struts exceed bounds")
  if model.settings.gapModel == GapModel.legacy and
      (model.settings.gaps != 0 or model.settings.struts != LayoutStruts()):
    fail("legacy gaps cannot carry uniform gap settings")
  var assignedNumbers = initHashSet[int]()
  for assignment in model.settings.workspaceAssignments:
    if assignment.number < 1 or assignment.number > 9 or assignment.outputKey == 0 or
        assignment.number in assignedNumbers:
      fail("workspace assignments are invalid")
    assignedNumbers.incl(assignment.number)
  var assignedKeys = initHashSet[uint64]()
  for _, output in model.outputs.pairs:
    if output.policyKey != 0:
      if output.policyKey in assignedKeys:
        fail("live output policy keys are ambiguous")
      assignedKeys.incl(output.policyKey)
  for _, affinity in model.affinities.pairs:
    if affinity.policyKey != 0:
      if affinity.policyKey in assignedKeys:
        fail("saved output policy keys are ambiguous")
      assignedKeys.incl(affinity.policyKey)
  var seenLayouts = initHashSet[LayoutMode]()
  for layout in model.settings.layoutCycle:
    if layout in seenLayouts:
      fail("policy layout cycle contains duplicates")
    seenLayouts.incl(layout)
  if not model.windows.validateDense() or not model.columns.validateDense() or
      not model.views.validateDense() or not model.tags.validateDense() or
      not model.outputs.validateDense():
    fail("policy dense entity index is invalid")
  if model.outputOrder.len != model.outputs.len or
      model.windowOrder.len != model.windows.len or
      model.columnOrder.len != model.columns.len:
    fail("policy indexes and ordered identities diverged")
  if model.outputs.len > 0 and model.activeOutput notin model.outputs:
    fail("policy active output is invalid")
  for id in model.windows.ids:
    if uint32(id) == 0 or uint32(id) > model.counters.windows:
      fail("policy window counter is invalid")
  for id in model.columns.ids:
    if uint32(id) == 0 or uint32(id) > model.counters.columns:
      fail("policy column counter is invalid")
  for id in model.views.ids:
    if uint32(id) == 0 or uint32(id) > model.counters.views:
      fail("policy view counter is invalid")
    let view = model.views[id]
    if view.masterCount < 1 or view.masterCount > maxMasterCount or
        uint32(view.masterRatio) < uint32(minMasterRatio) or
        uint32(view.masterRatio) > uint32(maxMasterRatio):
      fail("policy view master area is outside its bounds")
  for id in model.tags.ids:
    if uint32(id) == 0 or uint32(id) > model.counters.tags:
      fail("policy tag counter is invalid")
  for id in model.outputs.ids:
    if uint32(id) == 0 or uint32(id) > model.counters.outputs:
      fail("policy output counter is invalid")
  var seenViews = initHashSet[ViewId]()
  for outputId in model.outputOrder:
    let output = model.outputs[outputId]
    if output.id != outputId or output.bounds.width <= 0 or output.bounds.height <= 0 or
        output.views.len == 0 or output.activeView notin output.views:
      fail("policy output is invalid")
    for viewId in output.views:
      if viewId notin model.views or viewId in seenViews or
          model.viewTagIds(viewId).len == 0 or
          model.views[viewId].preferredOutput == nullOutputId:
        fail("policy view is invalid")
      # A camera this far from any strip is a corrupt checkpoint. Raising here
      # is what makes the restore path discard it and start fresh, instead of
      # restoring a crash: die on the offset, restart, restore the same
      # offset, die again.
      for offset in [
        model.views[viewId].viewportOffset,
        model.views[viewId].viewportOffsetY,
        model.views[viewId].camera.position,
        model.views[viewId].cameraY.position,
        model.views[viewId].openingOffset,
        model.views[viewId].openingOffsetY,
      ]:
        if abs(int64(offset)) > int64(maxViewportOffset):
          fail("policy view camera offset is corrupt")
      var seenViewTags = initHashSet[TagId]()
      for tagId in model.viewTagIds(viewId):
        if tagId notin model.tags or tagId in seenViewTags or
            model.tags[tagId].kind == TagKind.scratchpad:
          fail("policy view tag membership is invalid")
        seenViewTags.incl(tagId)
      seenViews.incl(viewId)
    if output.focusedWindow != nullWindowId:
      if output.focusedWindow notin model.windows:
        fail("policy output focus is invalid")
      let focus = model.windows[output.focusedWindow]
      if focus.homeOutput != outputId or not focus.capabilities.focusable or (
        focus.id != model.visibleScratchpad and
        not model.windowTagIds(focus.id).intersects(model.viewTagIds(output.activeView))
      ) or focus.minimized:
        fail("policy output focus is invalid")
    if output.focusHistory.len > maxFocusHistory:
      fail("policy focus history is excessive")
    var seenFocus = initHashSet[WindowId]()
    for windowId in output.focusHistory:
      if windowId notin model.windows or windowId in seenFocus or
          model.windows[windowId].homeOutput != outputId:
        fail("policy focus history is invalid")
      seenFocus.incl(windowId)
  if seenViews.len != model.views.len:
    fail("policy contains a detached view")
  if model.recentFocus.len > maxRecentFocus:
    fail("policy recent focus is excessive")
  var seenRecent = initHashSet[WindowId]()
  for windowId in model.recentFocus:
    if windowId notin model.windows or windowId in seenRecent:
      fail("policy recent focus is invalid")
    seenRecent.incl(windowId)
  let switcher = model.recentWindows
  if switcher.active:
    var seenCandidates = initHashSet[WindowId]()
    for windowId in switcher.candidates:
      if windowId notin model.windows or windowId in seenCandidates:
        fail("recent-windows candidate is invalid")
      seenCandidates.incl(windowId)
    # An open switcher may be empty: its scope holds no window, as niri's
    # can. It then selects nothing, recorded as index 0.
    if (switcher.candidates.len == 0 and switcher.selected != 0) or (
      switcher.candidates.len > 0 and
      switcher.selected notin 0 .. switcher.candidates.high
    ):
      fail("recent-windows selection is invalid")
  elif switcher.visible or switcher.candidates.len != 0 or switcher.selected != 0 or
      switcher.owners.len != 0:
    fail("closed recent-windows switcher retains state")
  # Chord identities are issued, unique, and bounded by the terminals Sophia
  # can owe.
  var seenChords = initHashSet[RecentChordId]()
  for chord in switcher.owners:
    if uint32(chord) notin 1'u32 .. switcher.lastChord or chord in seenChords:
      fail("recent-windows chord ownership is invalid")
    seenChords.incl(chord)
  if seenChords.len > maxRecentWindowChords:
    fail("recent-windows chord ownership exceeds its bound")
  for windowId in model.windowOrder:
    let window = model.windows[windowId]
    if window.id != windowId or window.homeOutput notin model.outputs or
        window.preferredOutput == nullOutputId or window.column notin model.columns or
        model.windowTagIds(windowId).len == 0 or
        uint32(window.heightScale) < uint32(minimumScale) or
        uint32(window.tileWeight) notin uint32(minTileWeight) .. uint32(maxTileWeight):
      fail("policy window is invalid")
    if window.parent == windowId or
        (window.parent != nullWindowId and window.parent notin model.windows):
      fail("policy window parent relation is invalid")
    var ancestor = window.parent
    var depth = 0
    while ancestor != nullWindowId:
      inc depth
      if depth > model.windows.len or ancestor == windowId:
        fail("policy window parent relation is cyclic")
      ancestor = model.windows[ancestor].parent
    var seenWindowTags = initHashSet[TagId]()
    for tagId in model.windowTagIds(windowId):
      if tagId notin model.tags or tagId in seenWindowTags:
        fail("policy window tag membership is invalid")
      seenWindowTags.incl(tagId)
    if window.constraints.minWidth < 0 or window.constraints.minHeight < 0 or
        window.constraints.maxWidth < 0 or window.constraints.maxHeight < 0 or
        (window.constraints.minWidth == 0) != (window.constraints.minHeight == 0) or
        (window.constraints.maxWidth == 0) != (window.constraints.maxHeight == 0) or (
      window.constraints.minWidth > 0 and window.constraints.maxWidth > 0 and (
        window.constraints.minWidth > window.constraints.maxWidth or
        window.constraints.minHeight > window.constraints.maxHeight
      )
    ):
      fail("policy window constraints are invalid")
    if window.floating and
        not model.outputs[window.homeOutput].bounds.contains(window.floatingGeometry):
      fail("floating window geometry is invalid")
    if (window.fullscreen and window.maximized) or
        (window.minimized and (window.fullscreen or window.maximized)):
      fail("policy presentation state is invalid")
  var seenWindows = initHashSet[WindowId]()
  for columnId in model.columnOrder:
    let column = model.columns[columnId]
    if column.id != columnId or column.homeOutput notin model.outputs or
        column.preferredOutput == nullOutputId or column.windows.len == 0 or
        not column.width.isBoundedExtent():
      fail("policy column is invalid")
    for windowId in column.windows:
      if windowId notin model.windows or windowId in seenWindows or
          model.windows[windowId].column != columnId or
          model.windows[windowId].homeOutput != column.homeOutput:
        fail("policy column membership is invalid")
      seenWindows.incl(windowId)
  if seenWindows.len != model.windows.len:
    fail("policy contains a detached window")
  if model.windowTags.len != model.windows.len or model.viewTags.len != model.views.len:
    fail("policy tag relationship indexes diverged")
  var seenSlots = initHashSet[uint32]()
  for tagId, tag in model.tags.pairs:
    if tag.id != tagId or tag.slot == 0 or tag.slot > maxTagBits or tag.slot in seenSlots or
        tag.name.len > maxWorkspaceNameBytes or '\0' in tag.name:
      fail("policy tag entity is invalid")
    seenSlots.incl(tag.slot)
    if (tag.kind == TagKind.scratchpad) != (tagId == model.scratchpadTag) or
        (tag.kind == TagKind.scratchpad) != (tag.slot == scratchpadTagSlot):
      fail("private scratchpad tag identity is invalid")
    if tag.kind == TagKind.dynamic and not model.workspaceOccupied(tagId):
      var active = false
      for outputId in model.outputOrder:
        if tagId in model.viewTagIds(model.outputs[outputId].activeView):
          active = true
          break
      if not active:
        fail("policy retains an inactive empty dynamic workspace")
  if model.scratchpadTag != nullTagId and model.scratchpadTag notin model.tags:
    fail("private scratchpad tag is invalid")
  if model.scratchpadOrder.len != model.scratchpadRestore.len or
      model.scratchpadOrder.len > maxScratchpads:
    fail("scratchpad relationship indexes diverged")
  var seenScratchpads = initHashSet[WindowId]()
  for windowId in model.scratchpadOrder:
    if windowId notin model.windows or windowId in seenScratchpads or
        windowId notin model.scratchpadRestore or model.scratchpadTag == nullTagId or
        model.windowTagIds(windowId) != @[model.scratchpadTag]:
      fail("scratchpad relationship is invalid")
    let restore = model.scratchpadRestore[windowId]
    if restore.tags.len == 0 or restore.output == nullOutputId:
      fail("scratchpad restore relationship is invalid")
    var seenRestoreTags = initHashSet[TagId]()
    for tagId in restore.tags:
      if tagId notin model.tags or tagId == model.scratchpadTag or
          tagId in seenRestoreTags:
        fail("scratchpad restore membership is invalid")
      seenRestoreTags.incl(tagId)
    seenScratchpads.incl(windowId)
  if model.visibleScratchpad != nullWindowId and
      model.visibleScratchpad notin seenScratchpads:
    fail("visible scratchpad is invalid")
  for slot, windowId in model.namedScratchpads.pairs:
    if slot == nullScratchpadSlotId or windowId notin seenScratchpads:
      fail("named scratchpad relationship is invalid")
  for groupId in model.groups.ids:
    let group = model.groups[groupId]
    if groupId == nullGroupId or group.id != groupId or group.windows.len < 2 or
        group.windows.len > maxGroupMembers or group.activeWindow notin group.windows:
      fail("window group is invalid")
    var seenMembers = initHashSet[WindowId]()
    for windowId in group.windows:
      if windowId notin model.windows or windowId in seenMembers or
          model.groupOfWindow.getOrDefault(windowId, nullGroupId) != groupId:
        fail("window group membership disagrees with its index")
      seenMembers.incl(windowId)
  for windowId, groupId in model.groupOfWindow.pairs:
    if groupId notin model.groups or windowId notin model.groups[groupId].windows:
      fail("window group index names a membership the group does not hold")
  if model.minimizedOrder.len > maxMinimizedHistory:
    fail("minimized history is excessive")
  var seenMinimized = initHashSet[WindowId]()
  for windowId in model.minimizedOrder:
    if windowId notin model.windows or windowId in seenMinimized or
        not model.windows[windowId].minimized:
      fail("minimized history is invalid")
    seenMinimized.incl(windowId)
  if model.affinityOrder.len != model.affinities.len or
      model.affinityOrder.len > maxOutputAffinities:
    fail("output affinities are invalid")
  var seenAffinities = initHashSet[OutputId]()
  var previousOrder = 0'u64
  for outputId in model.affinityOrder:
    if outputId in seenAffinities or outputId in model.outputs or
        outputId notin model.affinities:
      fail("output affinity identity is invalid")
    let affinity = model.affinities[outputId]
    if affinity.output != outputId or affinity.views.len == 0 or
        affinity.disconnectedOrder <= previousOrder:
      fail("output affinity record is invalid")
    for viewId in affinity.views:
      if viewId notin model.views:
        fail("output affinity view is invalid")
    seenAffinities.incl(outputId)
    previousOrder = affinity.disconnectedOrder
  if previousOrder > model.counters.disconnects:
    fail("output disconnect counter is invalid")
