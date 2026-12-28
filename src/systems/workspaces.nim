import std/[options, sets]

import ../types/[core, model]
import ../policy/entity_store
import ../state/[queries, values]
import ../entities/[focus_ops, output_ops, tag_ops, view_ops, workspace_assignment]

import ./placement

## Workspace and view policy: which view is active, which tags a view selects,
## and how dynamic workspaces come and go.

proc activateView*(model: var PolicyModel, outputId: OutputId, viewId: ViewId) =
  let output = model.output(outputId)
  if output.isNone or viewId notin output.get().views:
    fail("view does not belong to the output")
  let changed = output.get().activeView != viewId
  model.outputs[outputId].activeView = viewId
  let focus = model.outputs[outputId].focusedWindow
  if focus != nullWindowId:
    let window = model.window(focus)
    let tags = model.viewTagIds(viewId)
    if window.isNone or window.get().homeOutput != outputId or (
      focus != model.visibleScratchpad and not model.windowTagIds(focus).intersects(
        tags
      )
    ):
      model.outputs[outputId].focusedWindow = nullWindowId
  # Returning to a view must select its remembered focus before layout
  # decides which tiled window receives edge-maximized geometry.
  if changed and outputId == model.activeOutput and
      model.outputs[outputId].focusedWindow == nullWindowId:
    let eligible = model.eligibleWindows(outputId).toHashSet()
    for index in countdown(model.outputs[outputId].focusHistory.high, 0):
      let remembered = model.outputs[outputId].focusHistory[index]
      if remembered notin eligible:
        continue
      let window = model.window(remembered).get()
      if window.capabilities.focusable and not window.minimized:
        if window.maximized:
          model.setFocus(outputId, remembered)
        break
  discard model.pruneDynamicWorkspaces()

proc focusOccupiedWorkspaceRelative*(
    model: var PolicyModel, outputId: OutputId, delta: int
) =
  if outputId notin model.outputs:
    fail("occupied workspace output does not exist")
  var occupied: seq[TagId]
  for slot in 1'u32 .. maxWorkspaceTagSlot:
    let tagId = model.tagIdForSlot(slot)
    if tagId != nullTagId and model.workspaceOccupied(tagId):
      occupied.add(tagId)
  if occupied.len == 0:
    return
  let activeTags = model.viewTagIds(model.outputs[outputId].activeView)
  var current = -1
  for index, tagId in occupied:
    if tagId in activeTags:
      current = index
      break
  let targetIndex =
    if current < 0:
      if delta < 0: occupied.high else: 0
    else:
      wrappedIndex(current, delta, occupied.len)
  let target = occupied[targetIndex]
  var targetOutput = nullOutputId
  var targetView = nullViewId
  for candidateOutput in model.outputOrder:
    for viewId in model.outputs[candidateOutput].views:
      if target in model.viewTagIds(viewId) and
          (targetOutput == nullOutputId or candidateOutput == outputId):
        targetOutput = candidateOutput
        targetView = viewId
  if targetOutput == nullOutputId:
    fail("occupied workspace has no live view")
  model.setActiveOutput(targetOutput)
  model.activateView(targetOutput, targetView)

proc reconcilePolicySettings*(model: var PolicyModel) =
  ## Prepare a configuration candidate against stable logical state. Existing
  ## native layout selections survive when the new cycle still admits them;
  ## removed fixed profile views never recycle identity or discard window tags.
  if model.settings.viewCount < 1 or model.settings.viewCount > 9 or
      model.settings.layoutCycle.len == 0:
    fail("policy settings candidate is invalid")
  if model.settings.masterCount < 1 or model.settings.masterCount > maxMasterCount or
      uint32(model.settings.masterRatio) < uint32(minMasterRatio) or
      uint32(model.settings.masterRatio) > uint32(maxMasterRatio) or
      model.settings.gapStep < 1 or model.settings.gapStep > maxGap or
      model.settings.outerGap < 0 or model.settings.outerGap > maxGap or
      model.settings.innerGap < 0 or model.settings.innerGap > maxGap:
    fail("policy layout settings candidate is outside its bounds")
  if model.settings.presetColumnWidths.len > maxSizePresets or
      model.settings.presetRowHeights.len > maxSizePresets:
    fail("policy size presets exceed their bound")
  for preset in model.settings.presetColumnWidths & model.settings.presetRowHeights:
    if preset.kind == LayoutExtentKind.automatic or not preset.isBoundedExtent():
      fail("policy size preset is outside its bounds")
  # A default that was never chosen leaves columns with nothing to fall back
  # to, so it is refused here rather than failing later inside the strip.
  if model.settings.defaultColumnWidth.kind == LayoutExtentKind.automatic or
      not model.settings.defaultColumnWidth.isBoundedExtent():
    fail("policy default column width is outside its bounds")
  if not model.settings.defaultRowHeight.isBoundedExtent():
    fail("policy default row height is outside its bounds")
  for pair in [
    (
      model.settings.scratchpadWidthPercent, model.settings.scratchpadHeightPercent,
      false,
    ),
    (model.settings.floatingWidthPercent, model.settings.floatingHeightPercent, true),
  ]:
    for value in [pair[0], pair[1]]:
      if (value == 0 and not pair[2]) or value < 0 or
          (value != 0 and (value < 10 or value > 100)):
        fail("policy placement size percentage is outside its bounds")
  model.settings.validateWorkspaceAssignments()
  var namedSlots = initHashSet[int]()
  for entry in model.settings.viewNames:
    if entry.slot < 1 or
        entry.slot > (
          if model.settings.workspaceAssignments.len > 0: 9
          else: model.settings.viewCount
        ) or entry.slot in namedSlots or entry.name.len == 0 or
        entry.name.len > maxViewNameBytes:
      fail("policy view name candidate is invalid")
    namedSlots.incl(entry.slot)
  var layoutSlots = initHashSet[int]()
  for entry in model.settings.viewLayouts:
    if entry.slot < 1 or
        entry.slot > (
          if model.settings.workspaceAssignments.len > 0: 9
          else: model.settings.viewCount
        ) or entry.slot in layoutSlots:
      fail("policy view layout candidate is invalid")
    layoutSlots.incl(entry.slot)
  for viewId in model.views.ids:
    if model.views[viewId].layout notin model.settings.layoutCycle:
      model.views[viewId].layout = model.settings.layoutCycle[0]
  # A dynamic workspace whose number the profile now takes is that workspace.
  if model.settings.workspaceAssignments.len == 0:
    for tagId in model.tags.ids:
      if model.tags[tagId].kind == TagKind.dynamic and
          model.tags[tagId].slot <= uint32(model.settings.viewCount):
        model.tags[tagId].kind = TagKind.profile
  let outputs = model.outputOrder
  for outputId in outputs:
    # An empty view takes the profile's master area. One with windows keeps the
    # area the operator gave it.
    for viewId in model.outputs[outputId].views:
      if not model.viewOccupied(outputId, viewId):
        model.setViewMaster(
          viewId, model.settings.masterCount, model.settings.masterRatio
        )
    if model.settings.workspaceAssignments.len > 0:
      if model.outputs[outputId].policyKey == 0:
        continue # The next authenticated snapshot supplies the stable key.
      model.ensureViewCount(outputId, model.settings.viewCount)
      for entry in model.settings.viewNames:
        let viewId = model.profileViewForSlot(outputId, uint32(entry.slot))
        if viewId != nullViewId:
          for tagId in model.viewTagIds(viewId):
            model.setWorkspaceName(tagId, entry.name)
      continue
    for slot in 1'u32 .. uint32(model.settings.viewCount):
      if model.profileViewForSlot(outputId, slot) == nullViewId:
        let created = model.addView(outputId, [model.profileTag(slot)])
        # The profile sets a view's starting layout; a runtime switch wins
        # from then on, so this applies only when the view is born.
        for entry in model.settings.viewLayouts:
          if uint32(entry.slot) == slot:
            model.views[created].layout = entry.layout
    var removed: seq[ViewId]
    for viewId in model.outputs[outputId].views:
      let tags = model.viewTagIds(viewId)
      if tags.len == 1 and model.tags[tags[0]].kind == TagKind.profile and
          model.tags[tags[0]].slot > uint32(model.settings.viewCount):
        removed.add(viewId)
    if model.outputs[outputId].activeView in removed:
      model.activateView(outputId, model.profileViewForSlot(outputId, 1))
    for viewId in removed:
      model.removeView(viewId)
    for entry in model.settings.viewNames:
      let viewId = model.profileViewForSlot(outputId, uint32(entry.slot))
      if viewId != nullViewId:
        for tagId in model.viewTagIds(viewId):
          model.setWorkspaceName(tagId, entry.name)
    var ordered: seq[ViewId]
    for slot in 1'u32 .. uint32(model.settings.viewCount):
      let viewId = model.profileViewForSlot(outputId, slot)
      if viewId != nullViewId:
        ordered.add(viewId)
    for viewId in model.outputs[outputId].views:
      if viewId notin ordered:
        ordered.add(viewId)
    model.outputs[outputId].views = ordered

proc toggleViewTagSlot*(model: var PolicyModel, outputId: OutputId, slot: int) =
  if outputId notin model.outputs or slot < 1 or slot > int(maxWorkspaceTagSlot):
    fail("view tag slot is outside the bounded range")
  let viewId = model.outputs[outputId].activeView
  let current = model.viewTagMask(viewId)
  let next = TagMask(uint64(current) xor uint64(tagForSlot(uint32(slot))))
  if next != emptyTagMask:
    model.setViewTags(outputId, viewId, next)

proc toggleFocusedWindowTagSlot*(
    model: var PolicyModel, outputId: OutputId, slot: int
) =
  if outputId notin model.outputs or slot < 1 or slot > int(maxWorkspaceTagSlot):
    fail("window tag slot is outside the bounded range")
  let windowId = model.outputs[outputId].focusedWindow
  if windowId == nullWindowId:
    return
  let current = model.windowTagMask(windowId)
  let next = TagMask(uint64(current) xor uint64(tagForSlot(uint32(slot))))
  if next != emptyTagMask:
    model.setWindowTags(windowId, next)

proc activateViewRelative*(model: var PolicyModel, outputId: OutputId, delta: int) =
  if outputId notin model.outputs:
    fail("view output does not exist")
  let views = model.outputs[outputId].views
  let current = views.find(model.outputs[outputId].activeView)
  if views.len == 0 or current < 0:
    fail("output has no active view")
  model.activateView(outputId, views[wrappedIndex(current, delta, views.len)])

proc activateViewSlot*(model: var PolicyModel, outputId: OutputId, slot: int) =
  if model.settings.workspaceAssignments.len > 0:
    let (owner, view) = model.workspaceHost(slot)
    if owner == nullOutputId:
      fail("workspace has no live host")
    model.setActiveOutput(owner)
    model.activateView(owner, view)
    return
  if outputId notin model.outputs or slot < 1 or slot > model.outputs[outputId].views.len:
    fail("view slot is outside the active profile")
  model.activateView(outputId, model.outputs[outputId].views[slot - 1])

proc moveFocusedToViewSlot*(model: var PolicyModel, outputId: OutputId, slot: int) =
  if model.settings.workspaceAssignments.len > 0:
    let (owner, view) = model.workspaceHost(slot)
    if owner == nullOutputId or outputId notin model.outputs:
      fail("workspace has no live host")
    let window = model.outputs[outputId].focusedWindow
    if window == nullWindowId:
      return
    model.adoptWindowOutput(window, owner)
    model.setWindowTagIds(window, model.viewTagIds(view))
    model.setActiveOutput(owner)
    model.activateView(owner, view)
    model.setFocus(owner, window)
    return
  if outputId notin model.outputs or slot < 1 or slot > model.outputs[outputId].views.len:
    fail("view slot is outside the active profile")
  let window = model.outputs[outputId].focusedWindow
  if window == nullWindowId:
    return
  let view = model.outputs[outputId].views[slot - 1]
  model.setWindowTagIds(window, model.viewTagIds(view))
  model.activateView(outputId, view)
  model.setFocus(outputId, window)

proc placeWindowInViewSlot*(
    model: var PolicyModel, windowId: WindowId, outputId: OutputId, slot: int
) =
  ## Policy-local interpretation of an opaque launch class. Placement changes
  ## membership only; it does not switch the user's active view.
  if model.settings.workspaceAssignments.len > 0:
    let (owner, view) = model.workspaceHost(slot)
    if owner == nullOutputId:
      fail("launch workspace has no live host")
    model.adoptWindowOutput(windowId, owner)
    model.setWindowTagIds(windowId, model.viewTagIds(view))
    return
  if windowId notin model.windows or outputId notin model.outputs or slot < 1 or
      slot > model.outputs[outputId].views.len:
    fail("launch placement view slot is outside the active profile")
  model.adoptWindowOutput(windowId, outputId)
  let view = model.outputs[outputId].views[slot - 1]
  model.setWindowTagIds(windowId, model.viewTagIds(view))

proc addDynamicWorkspace*(
    model: var PolicyModel, outputId: OutputId, name = ""
): ViewId =
  if outputId notin model.outputs:
    fail("dynamic workspace output does not exist")
  if name.len > maxWorkspaceNameBytes or '\0' in name:
    fail("workspace name is invalid")
  discard model.pruneDynamicWorkspaces()
  let slot = model.nextDynamicWorkspaceSlot()
  if slot == 0 or (model.settings.workspaceAssignments.len > 0 and slot > 9):
    fail("dynamic workspace slots are exhausted")
  result = model.addDynamicView(outputId, slot, name)
  model.activateView(outputId, result)
