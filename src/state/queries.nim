import std/[algorithm, options, sequtils, tables]

import ../types/[core, model]
import ../policy/entity_store
import ./values

## Read-only questions about a `PolicyModel`. A query never mutates; it answers
## from the indexes that `src/entities` maintains.

proc nextTagSlot*(model: PolicyModel): uint32 =
  for _, tag in model.tags.pairs:
    result = max(result, tag.slot)

proc outputIds*(model: PolicyModel): seq[OutputId] =
  model.outputOrder

proc column*(model: PolicyModel, id: ColumnId): Option[ColumnData] =
  if id in model.columns:
    some(model.columns[id])
  else:
    none(ColumnData)

proc windowIds*(model: PolicyModel): seq[WindowId] =
  model.windowOrder

proc output*(model: PolicyModel, id: OutputId): Option[OutputData] =
  if id in model.outputs:
    some(model.outputs[id])
  else:
    none(OutputData)

proc window*(model: PolicyModel, id: WindowId): Option[WindowData] =
  if id in model.windows:
    some(model.windows[id])
  else:
    none(WindowData)

proc view*(model: PolicyModel, id: ViewId): Option[ViewData] =
  if id in model.views:
    some(model.views[id])
  else:
    none(ViewData)

proc windowTagIds*(model: PolicyModel, id: WindowId): seq[TagId] =
  if id in model.windowTags:
    model.windowTags[id]
  else:
    @[]

proc viewTagIds*(model: PolicyModel, id: ViewId): seq[TagId] =
  if id in model.viewTags:
    model.viewTags[id]
  else:
    @[]

proc tagsToMask*(model: PolicyModel, tags: openArray[TagId]): TagMask =
  var bits = 0'u64
  for tagId in tags:
    if tagId notin model.tags:
      fail("tag membership names an unknown tag")
    let slot = model.tags[tagId].slot
    if slot == 0 or slot > maxTagBits:
      fail("tag slot is outside Hagia's bounded range")
    bits = bits or uint64(tagForSlot(slot))
  TagMask(bits)

proc windowTagMask*(model: PolicyModel, id: WindowId): TagMask =
  model.tagsToMask(model.windowTagIds(id))

proc viewTagMask*(model: PolicyModel, id: ViewId): TagMask =
  model.tagsToMask(model.viewTagIds(id))

proc tagIdForSlot*(model: PolicyModel, slot: uint32): TagId =
  if slot == 0 or slot > maxTagBits:
    return nullTagId
  for tagId, tag in model.tags.pairs:
    if tag.slot == slot:
      return tagId
  nullTagId

proc workspaceOccupied*(model: PolicyModel, tagId: TagId): bool =
  if tagId notin model.tags:
    return false
  for windowId in model.windowOrder:
    if tagId in model.windowTagIds(windowId):
      return true
  for _, restore in model.scratchpadRestore.pairs:
    if tagId in restore.tags:
      return true

proc viewOccupied*(model: PolicyModel, outputId: OutputId, viewId: ViewId): bool =
  ## Whether the output holds a window that belongs to the view, a window put
  ## away in a scratchpad included. Outputs can share a tag, so the tag alone
  ## does not answer this.
  let tags = model.viewTagIds(viewId)
  for windowId in model.windowOrder:
    if model.windows[windowId].homeOutput != outputId:
      continue
    if model.windowTagIds(windowId).intersects(tags) or (
      windowId in model.scratchpadRestore and
      model.scratchpadRestore[windowId].tags.intersects(tags)
    ):
      return true

proc nextDynamicWorkspaceSlot*(model: PolicyModel): uint32 =
  let first = uint32(model.settings.viewCount + 1)
  if first > maxWorkspaceTagSlot:
    return 0
  for slot in first .. maxWorkspaceTagSlot:
    var reserved = false
    for assignment in model.settings.workspaceAssignments:
      if uint32(assignment.number) == slot:
        reserved = true
    if not reserved and model.tagIdForSlot(slot) == nullTagId:
      return slot

proc newWorkspaceSlot*(model: PolicyModel): uint32 =
  ## Assigned outputs keep user-created workspaces within the number keys.
  result = model.nextDynamicWorkspaceSlot()
  if model.settings.workspaceAssignments.len > 0 and result > 9:
    result = 0

proc overviewSpare*(model: PolicyModel, outputId: OutputId): Option[ViewId] =
  ## The active empty view stays selected when the overview is reopened.
  ## Minimized and stashed windows still occupy their home view.
  let output = model.output(outputId)
  if output.isNone:
    return
  let active = output.get().activeView
  if not model.viewOccupied(outputId, active):
    return some(active)
  for view in output.get().views:
    if view != active and not model.viewOccupied(outputId, view):
      return some(view)
  if model.newWorkspaceSlot() != 0:
    return some(nullViewId)

proc profileViewForSlot*(model: PolicyModel, outputId: OutputId, slot: uint32): ViewId =
  for viewId in model.outputs[outputId].views:
    let tags = model.viewTagIds(viewId)
    if tags.len == 1 and model.tags[tags[0]].kind == TagKind.profile and
        model.tags[tags[0]].slot == slot:
      return viewId
  nullViewId

proc eligibleWindows*(model: PolicyModel, outputId: OutputId): seq[WindowId] =
  let output = model.output(outputId)
  if output.isNone:
    fail("projection output does not exist")
  let view = model.view(output.get().activeView)
  if view.isNone:
    fail("projection output has no active view")
  for windowId in model.windowOrder:
    let window = model.windows[windowId]
    if window.kind != WindowKind.popup and window.homeOutput == outputId and (
      windowId == model.visibleScratchpad or
      model.windowTagIds(windowId).intersects(model.viewTagIds(view.get().id))
    ):
      result.add(windowId)

proc tiledColumnIds*(model: PolicyModel, outputId: OutputId): seq[ColumnId] =
  ## Columns homed to an output, in the order a scroller lays them left to
  ## right. Emptiness is not judged here; ask `columnWindows` for that.
  for columnId in model.columnOrder:
    if model.columns[columnId].homeOutput == outputId:
      result.add(columnId)

proc columnWindows*(
    model: PolicyModel, columnId: ColumnId, eligible: openArray[WindowId]
): seq[WindowId] =
  ## The windows a projection stacks in one column, top to bottom: those the
  ## caller found eligible, minus the floating ones a layout never positions.
  for windowId in model.columns[columnId].windows:
    if windowId in eligible and not model.windows[windowId].floating:
      result.add(windowId)

proc tiledWindows*(
    model: PolicyModel, outputId: OutputId, eligible: openArray[WindowId]
): seq[WindowId] =
  ## The windows a master-stack or grid layout places, in the order it does.
  for columnId in model.tiledColumnIds(outputId):
    result.add(model.columnWindows(columnId, eligible))

proc resolvedLayout*(mode: LayoutMode, tiledCount: int): LayoutMode =
  ## A mixed layout is a rule about which layout to run, not a geometry of its
  ## own: a few windows read better as master and stack, more as a grid.
  if mode != LayoutMode.tgmix:
    mode
  elif tiledCount <= 3:
    LayoutMode.tile
  else:
    LayoutMode.grid

proc centerTileSides*(stack: openArray[WindowId]): tuple[left, right: seq[WindowId]] =
  ## Center-tile's stack joins its two sides alternately, so both fill evenly.
  for index, windowId in stack:
    if index mod 2 == 0:
      result.left.add(windowId)
    else:
      result.right.add(windowId)

proc visibleColumnIds*(model: PolicyModel, outputId: OutputId): seq[ColumnId] =
  ## The columns a layout would actually draw on an output: those holding at
  ## least one window the projection places.
  let eligible =
    model.eligibleWindows(outputId).filterIt(not model.windows[it].minimized)
  for columnId in model.tiledColumnIds(outputId):
    if model.columnWindows(columnId, eligible).len > 0:
      result.add(columnId)

proc visibleColumns*(model: PolicyModel, outputId: OutputId): seq[seq[WindowId]] =
  ## The same columns as `visibleColumnIds`, in the same order, as their
  ## ordered windows. Focus and movement both have to agree with what the user
  ## sees, so they ask this one question rather than each filtering their own.
  let eligible =
    model.eligibleWindows(outputId).filterIt(not model.windows[it].minimized)
  for columnId in model.tiledColumnIds(outputId):
    let windows = model.columnWindows(columnId, eligible)
    if windows.len > 0:
      result.add(windows)

proc defaultColumnExtent*(model: PolicyModel): LayoutExtent =
  ## What a column that never chose a width is showing. `automatic` is a
  ## sentinel meaning "never chosen", so anything that steps or compares a
  ## width has to resolve it first or it will reason about a column that is
  ## not the one on screen.
  model.settings.defaultColumnWidth

proc defaultRowExtent*(model: PolicyModel): LayoutExtent =
  ## What a vertical-scroller row that never chose a height is showing.
  ## Unset inherits the column default, so a profile that never mentions rows
  ## behaves exactly as it did before the key existed.
  if model.settings.defaultRowHeight.kind == LayoutExtentKind.automatic:
    model.defaultColumnExtent()
  else:
    model.settings.defaultRowHeight

proc scrollsVertically*(model: PolicyModel, outputId: OutputId): bool =
  outputId in model.outputs and model.outputs[outputId].activeView in model.views and
    model.views[model.outputs[outputId].activeView].layout == LayoutMode.verticalScroller

proc outputScrolls*(model: PolicyModel, outputId: OutputId): bool =
  model.views[model.outputs[outputId].activeView].layout in
    {LayoutMode.scroller, LayoutMode.verticalScroller}

proc alongAxisDefaultExtent*(model: PolicyModel, outputId: OutputId): LayoutExtent =
  ## The default extent along whichever axis this view scrolls. A column's
  ## width and a row's height are the same measurement seen from two
  ## directions, so the sizing keys have to ask which direction they are in.
  if model.scrollsVertically(outputId):
    model.defaultRowExtent()
  else:
    model.defaultColumnExtent()

proc alongAxisPresets*(model: PolicyModel, outputId: OutputId): seq[LayoutExtent] =
  ## The presets the cycle key steps through, by axis. An empty row list
  ## inherits the column presets for the same reason the default does.
  if model.scrollsVertically(outputId) and model.settings.presetRowHeights.len > 0:
    model.settings.presetRowHeights
  else:
    model.settings.presetColumnWidths

proc effectiveGaps*(model: PolicyModel): (int32, int32) =
  ## The outer and inner gaps a projection should use. `toggle-gaps` hides
  ## them without discarding what the profile configured, so the configured
  ## values stay readable and only their effect is suppressed.
  if model.settings.gapsEnabled:
    if model.settings.gapModel == GapModel.uniform:
      (model.settings.gaps, model.settings.gaps)
    else:
      (model.settings.outerGap, model.settings.innerGap)
  else:
    (0'i32, 0'i32)

proc placementSize*(bounds: Rect, widthPercent, heightPercent: int32): (int32, int32) =
  ## A configured percentage pair as pixels of an output. Zero means the
  ## caller's own default, so it answers the full bounds.
  let width =
    if widthPercent > 0:
      int32(int64(bounds.width) * int64(widthPercent) div 100)
    else:
      bounds.width
  let height =
    if heightPercent > 0:
      int32(int64(bounds.height) * int64(heightPercent) div 100)
    else:
      bounds.height
  (max(1'i32, width), max(1'i32, height))

proc columnRequestedWidth*(
    column: ColumnData, whenAutomatic: LayoutExtent, proportionBase, innerGap: int32
): int32 =
  ## What a column asks for, before any client says it cannot. Full width is a
  ## flag the column carries, not a width it was given, so the width it chose
  ## survives being maximised and comes back when the flag clears.
  ##
  ## `whenAutomatic` is the caller's business rather than this proc's, because
  ## the caller is the one that knows which axis it is on: along a vertical
  ## scroller the default a column falls back to is the row height.
  ##
  ## Kept apart from the clamped width below because the preset cycle has to
  ## compare against what was asked for: a column holding a client with a
  ## minimum shows the clamped width, which matches no preset, and the key
  ## would stop feeling continuous for exactly the clients that need it most.
  let extent =
    if column.fullWidth:
      proportionExtent(scaleOne)
    elif column.width.kind == LayoutExtentKind.automatic:
      whenAutomatic
    else:
      column.width
  extent.extentPixels(proportionBase, innerGap)

proc scrollerColumnWidth*(
    model: PolicyModel,
    column: ColumnData,
    windows: openArray[WindowId],
    proportionBase, innerGap: int32,
): int32 =
  ## One column's width, as the strip will lay it out.
  result =
    columnRequestedWidth(column, model.defaultColumnExtent(), proportionBase, innerGap)
  # A client that cannot be narrower than some size gets a column that fits
  # it. A proportion is a preference and a fixed extent a stronger one, but a
  # minimum is a fact, and a column narrower than its window would leave the
  # window overflowing it -- so the clamp applies to both kinds alike.
  var columnMinWidth = 0'i32
  var columnMaxWidth = 0'i32
  for windowId in windows:
    let constraints = model.windows[windowId].constraints
    if constraints.minWidth > columnMinWidth:
      columnMinWidth = constraints.minWidth
    if constraints.maxWidth > 0 and
        (columnMaxWidth == 0 or constraints.maxWidth < columnMaxWidth):
      columnMaxWidth = constraints.maxWidth
  if columnMaxWidth > 0 and columnMaxWidth >= columnMinWidth and result > columnMaxWidth:
    result = columnMaxWidth
  if result < columnMinWidth:
    result = columnMinWidth

proc layoutWorkArea*(model: PolicyModel, outputId: OutputId): Rect =
  ## Struts reserve tiling space independently of ordinary gaps. Edge expansion
  ## and fullscreen still use the original work area and physical bounds.
  let output = model.output(outputId)
  if output.isNone:
    fail("layout output does not exist")
  result = output.get().bounds
  let struts = model.settings.struts
  let width = int64(result.width) - int64(struts.left) - int64(struts.right)
  let height = int64(result.height) - int64(struts.top) - int64(struts.bottom)
  let x = int64(result.x) + int64(struts.left)
  let y = int64(result.y) + int64(struts.top)
  if width <= 0 or height <= 0:
    fail("output struts consume the viewport")
  # A negative strut grows the work area past the output, which is what asks
  # for gaps between tiles and none at the screen edge. It may not grow past
  # what the coordinates can carry.
  if width > int64(high(int32)) or height > int64(high(int32)) or x > int64(high(int32)) or
      y > int64(high(int32)) or x < int64(low(int32)) or y < int64(low(int32)):
    fail("output strut coordinates exceed bounds")
  result = Rect(x: int32(x), y: int32(y), width: int32(width), height: int32(height))

proc scrollerOuterGap*(model: PolicyModel, outerGap: int32): int32 =
  ## The camera already reserves one gap along the scrolling axis. Legacy
  ## profiles requested an additional inset; uniform gaps do not.
  if model.settings.gapModel == GapModel.uniform:
    0'i32
  else:
    max(0'i32, outerGap)

proc scrollerStrip*(
    model: PolicyModel, outputId: OutputId, outerGap, innerGap: int32
): ScrollerStrip =
  ## Lay the strip out without projecting it. A scroller does not divide the
  ## screen among its columns: each keeps the width it was given and the strip
  ## grows past the edge, which is the whole point of scrolling.
  let output = model.output(outputId)
  if output.isNone:
    raise newException(PolicyStateError, "projection output does not exist")
  let safeOuterGap = model.scrollerOuterGap(outerGap)
  let safeInnerGap = max(0'i32, innerGap)
  let inset = int64(model.layoutWorkArea(outputId).width) - int64(safeOuterGap) * 2
  result.usableWidth =
    if inset <= 0:
      0'i32
    elif inset > int64(high(int32)):
      high(int32)
    else:
      int32(inset)
  result.focused = -1
  if result.usableWidth == 0:
    raise newException(PolicyStateError, "output gaps consume the viewport")
  # A proportion is of the space a column can actually occupy, which is the
  # viewport less the gap it carries:
  # (working - gaps) * proportion - gaps.
  let proportionBase = max(1'i32, result.usableWidth - safeInnerGap)
  let eligible =
    model.eligibleWindows(outputId).filterIt(not model.windows[it].minimized)
  var virtualX = 0'i64
  for columnId in model.tiledColumnIds(outputId):
    let windows = model.columnWindows(columnId, eligible)
    if windows.len == 0:
      continue
    let width = model.scrollerColumnWidth(
      model.columns[columnId], windows, proportionBase, safeInnerGap
    )
    if virtualX > int64(high(int32)):
      raise newException(PolicyStateError, "scroller extent is excessive")
    if output.get().focusedWindow in windows:
      result.focused = result.positions.len
    result.positions.add(int32(virtualX))
    result.widths.add(width)
    virtualX += int64(width) + int64(safeInnerGap)

proc transpose*(rect: Rect): Rect =
  Rect(x: rect.y, y: rect.x, width: rect.height, height: rect.width)

proc adjacentOutput*(model: PolicyModel, outputId: OutputId, delta: int): OutputId =
  ## The display beside this one, in the direction asked for.
  ##
  ## Ordered by where the outputs actually sit rather than by the order they
  ## were discovered, because left and right are what the person in front of
  ## them means. There is no wrap: past the last display there is no display,
  ## and pretending otherwise is how walking right off one monitor lands you
  ## back at the far edge of the same one.
  result = nullOutputId
  if outputId notin model.outputs:
    return
  var ordered: seq[OutputId]
  for candidate in model.outputOrder:
    if candidate in model.outputs:
      ordered.add(candidate)
  ordered.sort(
    proc(left, right: OutputId): int =
      cmp(model.outputs[left].bounds.x, model.outputs[right].bounds.x)
  )
  let index = ordered.find(outputId)
  if index < 0:
    return
  let target = index + (if delta >= 0: 1 else: -1)
  if target < 0 or target >= ordered.len:
    return
  result = ordered[target]
