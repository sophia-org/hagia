import ../types/[core, model]
import ../state/[queries, values]
import std/options

proc clearOverview*(model: var PolicyModel) =
  model.overview = OverviewState()

proc requireOverviewView*(model: PolicyModel, selection: OverviewSelection) =
  if selection.view == nullViewId:
    if not model.overview.active or selection.window != nullWindowId or
        model.overviewSpare(selection.output) != some(nullViewId):
      fail("overview has no new workspace available")
    return
  let output = model.output(selection.output)
  if output.isNone or selection.view notin output.get().views:
    fail("overview selection has no current workspace")

proc setOverviewSelection*(model: var PolicyModel, selection: OverviewSelection) =
  model.requireOverviewView(selection)
  if selection.window != nullWindowId:
    let window = model.window(selection.window)
    if window.isNone or window.get().homeOutput != selection.output or
        window.get().minimized or not window.get().capabilities.focusable or
        not model.windowTagIds(selection.window).intersects(
          model.viewTagIds(selection.view)
        ):
      fail("overview selection has no eligible window")
  model.overview = OverviewState(active: true, selection: selection)
