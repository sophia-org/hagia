import std/[options, sequtils, tables]

import ../types/[core, model]
import ../policy/entity_store
import ../state/[id_gen, queries, values]

import ./[tag_ops, view_ops, window_ops]

## Output lifecycle, focus assignment, and reconnect affinity.

proc addOutput*(model: var PolicyModel, bounds: Rect, policyKey = 0'u64): OutputId =
  if bounds.width <= 0 or bounds.height <= 0:
    fail("output bounds must be positive")
  result = model.allocateOutputId()
  model.outputs[result] = OutputData(id: result, bounds: bounds, policyKey: policyKey)
  model.outputOrder.add(result)
  var first = 1'u32
  if model.settings.workspaceAssignments.len > 0:
    first = 0
    for assignment in model.settings.workspaceAssignments:
      if assignment.outputKey == policyKey and
          (first == 0 or uint32(assignment.number) < first):
        first = uint32(assignment.number)
    if first == 0:
      fail("output has no configured workspace assignment")
  let viewId = model.addView(result, [model.profileTag(first)])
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

proc forgetAffinity(model: var PolicyModel, id: OutputId) =
  if id notin model.affinities:
    return
  for viewId in model.affinities[id].views:
    if viewId in model.views and model.views[viewId].preferredOutput == id:
      for outputId in model.outputOrder:
        if viewId in model.outputs[outputId].views:
          model.views[viewId].preferredOutput = outputId
          break
  for windowId in model.windowOrder:
    if model.windows[windowId].preferredOutput == id:
      model.windows[windowId].preferredOutput = model.windows[windowId].homeOutput
  for columnId in model.columnOrder:
    if model.columns[columnId].preferredOutput == id:
      model.columns[columnId].preferredOutput = model.columns[columnId].homeOutput
  model.affinities.del(id)
  model.affinityOrder.keepItIf(it != id)

proc removeOutput*(model: var PolicyModel, id, fallback: OutputId): Option[OutputId] =
  if id == fallback or id notin model.outputs or fallback notin model.outputs:
    fail("output migration is invalid")
  let removed = model.outputs[id]
  if model.counters.disconnects == high(uint64):
    fail("output disconnect order is exhausted")
  inc model.counters.disconnects
  model.affinities[id] = OutputAffinity(
    output: id,
    policyKey: removed.policyKey,
    views: removed.views,
    activeView: removed.activeView,
    focusedWindow: removed.focusedWindow,
    disconnectedOrder: model.counters.disconnects,
  )
  model.affinityOrder.keepItIf(it != id)
  model.affinityOrder.add(id)
  let fallbackView = model.outputs[fallback].activeView
  if model.settings.workspaceAssignments.len == 0:
    model.viewTags[fallbackView] =
      model.viewTagIds(fallbackView).unionTags(model.viewTagIds(removed.activeView))
  for viewId in removed.views:
    if viewId notin model.outputs[fallback].views:
      model.outputs[fallback].views.add(viewId)
  for windowId in model.windowOrder:
    if model.windows[windowId].homeOutput == id:
      model.windows[windowId].homeOutput = fallback
      model.keepFloatingInside(windowId)
  for columnId in model.columnOrder:
    if model.columns[columnId].homeOutput == id:
      model.columns[columnId].homeOutput = fallback
  if model.outputs[fallback].focusedWindow == nullWindowId and
      removed.focusedWindow != nullWindowId:
    model.outputs[fallback].focusedWindow = removed.focusedWindow
  model.outputs.del(id)
  model.outputOrder.keepItIf(it != id)
  if model.activeOutput == id:
    model.activeOutput = fallback
  if model.affinityOrder.len > maxOutputAffinities:
    result = some(model.affinityOrder[0])
    model.forgetAffinity(result.get())

proc restoreOutput*(model: var PolicyModel, id: OutputId, bounds: Rect) =
  if bounds.width <= 0 or bounds.height <= 0:
    fail("output bounds must be positive")
  if id in model.outputs or id notin model.affinities:
    fail("output affinity cannot be restored")
  let saved = model.affinities[id]
  var views: seq[ViewId]
  for viewId in saved.views:
    if viewId notin model.views or model.views[viewId].preferredOutput != id:
      continue
    for outputId in model.outputOrder:
      model.outputs[outputId].views.keepItIf(it != viewId)
    views.add(viewId)
  for outputId in model.outputOrder:
    if model.outputs[outputId].activeView notin model.outputs[outputId].views:
      if model.outputs[outputId].views.len == 0:
        fail("restored output left its fallback without a view")
      model.outputs[outputId].activeView = model.outputs[outputId].views[0]
      model.outputs[outputId].focusedWindow = nullWindowId
  if views.len == 0:
    views.add(model.createView(id, [model.profileTag(1)]))
  let activeView =
    if saved.activeView in views:
      saved.activeView
    else:
      views[0]
  model.outputs[id] = OutputData(
    id: id,
    policyKey: saved.policyKey,
    bounds: bounds,
    views: views,
    activeView: activeView,
  )
  model.outputOrder.add(id)
  for windowId in model.windowOrder:
    if model.windows[windowId].preferredOutput == id:
      model.windows[windowId].homeOutput = id
      model.keepFloatingInside(windowId)
  for columnId in model.columnOrder:
    if model.columns[columnId].preferredOutput == id:
      model.columns[columnId].homeOutput = id
  # A migrated window may have been focused on its fallback. Once it returns,
  # that output no longer owns either its current focus or its history entry.
  # Keep the order of the windows that still belong to each surviving output.
  for outputId in model.outputOrder:
    if outputId == id:
      continue
    model.outputs[outputId].focusHistory.keepItIf(model.windows[it].homeOutput != id)
    let currentFocus = model.outputs[outputId].focusedWindow
    if currentFocus != nullWindowId and model.windows[currentFocus].homeOutput == id:
      model.outputs[outputId].focusedWindow = nullWindowId
  let focus = saved.focusedWindow
  if focus in model.windows and model.windows[focus].homeOutput == id and
      model.windows[focus].capabilities.focusable and not model.windows[focus].minimized and
      model.windowTagIds(focus).intersects(model.viewTagIds(activeView)):
    model.outputs[id].focusedWindow = focus
  model.affinities.del(id)
  model.affinityOrder.keepItIf(it != id)
