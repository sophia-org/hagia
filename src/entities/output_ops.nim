import std/[algorithm, sequtils, tables]

import ../types/[core, model]
import ../policy/entity_store
import ../state/[id_gen, queries, values]

import ./[focus_ops, tag_ops, view_ops, window_ops, workspace_assignment]

## Output lifecycle and focus assignment.

proc freeWorkspace(model: PolicyModel, number: int): ViewId =
  ## The view of this workspace if no window is on it and no output shows it.
  let (host, view) = model.workspaceHost(number)
  if host != nullOutputId and model.outputs[host].activeView != view and
      not model.workspaceOccupied(model.viewTagIds(view)[0]): view else: nullViewId

proc openEmptyWorkspace(model: var PolicyModel, id: OutputId, key: uint64): ViewId =
  ## What an assigned output shows when it comes. It takes no window, and no
  ## workspace that another output shows.
  result = nullViewId
  for slot in model.settings.assignedSlots(key):
    if model.workspaceHost(int(slot))[0] == nullOutputId:
      return model.addView(id, [model.profileTag(slot)])
    result = model.freeWorkspace(int(slot))
    if result != nullViewId:
      break
  if result == nullViewId:
    let unused = model.nextDynamicWorkspaceSlot()
    if unused notin 1'u32 .. 9'u32:
      for number in countdown(9, 1):
        result = model.freeWorkspace(number)
        if result != nullViewId:
          break
    if result == nullViewId:
      # Past 9 no number key reaches it. It goes once it is empty and hidden.
      return model.addDynamicView(id, unused)
  for host in model.outputOrder:
    model.outputs[host].views.keepItIf(it != result)
  model.outputs[id].views.add(result)

proc addOutput*(model: var PolicyModel, bounds: Rect, policyKey = 0'u64): OutputId =
  if bounds.width <= 0 or bounds.height <= 0:
    fail("output bounds must be positive")
  result = model.allocateOutputId()
  model.outputs[result] = OutputData(id: result, bounds: bounds, policyKey: policyKey)
  model.outputOrder.add(result)
  let viewId =
    if model.settings.workspaceAssignments.len > 0:
      model.openEmptyWorkspace(result, policyKey)
    else:
      model.addView(result, [model.profileTag(1)])
  model.outputs[result].activeView = viewId
  if model.activeOutput == nullOutputId:
    model.activeOutput = result

proc setActiveOutput*(model: var PolicyModel, id: OutputId) =
  if id notin model.outputs:
    fail("active output does not exist")
  model.activeOutput = id

proc updateOutput*(model: var PolicyModel, id: OutputId, bounds: Rect) =
  if bounds.width <= 0 or bounds.height <= 0:
    fail("output bounds must be positive")
  if id notin model.outputs:
    fail("output does not exist")
  model.outputs[id].bounds = bounds
  for windowId in model.windowOrder:
    if model.windows[windowId].homeOutput == id:
      model.keepFloatingInside(windowId)

proc replaceOutput*(
    model: var PolicyModel, id: OutputId, bounds: Rect, policyKey: uint64
) =
  ## Another monitor takes the place of this one, with all it holds.
  model.updateOutput(id, bounds)
  if model.outputs[id].policyKey != 0:
    model.outputs[id].policyKey = policyKey

proc lowestSlot(model: PolicyModel, viewId: ViewId): uint32 =
  model.viewTagIds(viewId).mapIt(model.tags[it].slot).min()

proc removeOutput*(model: var PolicyModel, id, fallback: OutputId) =
  ## Everything on it goes to `fallback` for good. Nothing remembers the way
  ## back. If it was in use, `fallback` shows its workspace, unless that one is
  ## empty.
  if id == fallback or id notin model.outputs or fallback notin model.outputs:
    fail("output migration is invalid")
  let removed = model.outputs[id]
  let inUse = model.viewTagIds(removed.activeView)
  var shown = nullViewId
  if model.activeOutput == id and (
    removed.focusedWindow != nullWindowId or
    model.windowOrder.anyIt(
      model.windows[it].homeOutput == id and model.windowTagIds(it).intersects(inUse)
    )
  ):
    shown = removed.activeView
  model.outputs.del(id)
  model.outputOrder.keepItIf(it != id)
  for windowId in model.windowOrder:
    if model.windows[windowId].homeOutput == id:
      model.windows[windowId].homeOutput = fallback
      model.keepFloatingInside(windowId)
  for columnId in model.columnOrder:
    if model.columns[columnId].homeOutput == id:
      model.columns[columnId].homeOutput = fallback
  for viewId in removed.views:
    # Without assignments every output has its own view of a number. The one
    # of the fallback shows the windows of both.
    let tags = model.viewTagIds(viewId)
    let same =
      if tags.len == 1:
        model.profileViewForSlot(fallback, model.tags[tags[0]].slot)
      else:
        nullViewId
    if same != nullViewId:
      if shown == viewId:
        shown = same
      model.removeView(viewId)
    else:
      model.outputs[fallback].views.add(viewId)
  let order = model.outputs[fallback].views.mapIt((model.lowestSlot(it), it))
  model.outputs[fallback].views = order.sortedByIt(it[0]).mapIt(it[1])
  if shown != nullViewId:
    model.outputs[fallback].activeView = shown
    model.outputs[fallback].focusedWindow = nullWindowId
    if removed.focusedWindow != nullWindowId:
      model.setFocus(fallback, removed.focusedWindow)
  elif model.outputs[fallback].focusedWindow == nullWindowId and
      removed.focusedWindow != nullWindowId and
      model.windowTagIds(removed.focusedWindow).intersects(
        model.viewTagIds(model.outputs[fallback].activeView)
      ):
    model.outputs[fallback].focusedWindow = removed.focusedWindow
  if model.activeOutput == id:
    model.activeOutput = fallback
  discard model.pruneDynamicWorkspaces()
