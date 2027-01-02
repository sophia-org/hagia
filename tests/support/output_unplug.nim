proc plugged(output, generation, key: uint64, x = 0'i32): SnapshotOutput =
  SnapshotOutput(
    output: output,
    generation: generation,
    policyKey: key,
    x: x,
    width: 1000,
    height: 700,
  )

proc shownSlot(model: PolicyModel, output: OutputId): uint32 =
  model.tags[model.viewTagIds(model.outputs[output].activeView)[0]].slot

proc slots(model: PolicyModel, output: OutputId): seq[uint32] =
  model.outputs[output].views.mapIt(model.tags[model.viewTagIds(it)[0]].slot)

proc fullModel(owners: openArray[uint64]): PolicyModel =
  ## Workspaces 1 .. 9 belong to these keys. No output is there yet.
  var candidate = AuthorityCandidate(
    authority: ProfileAuthority.policy,
    generation: 1,
    digest: repeat('a', 64),
    values: @[ProfileValue(key: "policy.view-count", encoded: "view-count 3")],
  )
  for index, key in owners:
    candidate.values.add(
      ProfileValue(
        key: "policy.workspace." & $(index + 1),
        encoded: "workspace " & $(index + 1) & " output-key=" & $key,
      )
    )
  initPolicyAdapter(candidate).model()

suite "monitors that go and come":
  test "a monitor that comes back is empty and takes no window and no focus":
    for assigned in [true, false]:
      for restarted in [false, true]:
        checkpoint("assigned=" & $assigned & " restarted=" & $restarted)
        let (leftKey, rightKey) =
          if assigned:
            (1'u64, 2'u64)
          else:
            (0'u64, 0'u64)
        var adapter =
          if assigned:
            initPolicyAdapter(assignedCandidate())
          else:
            initPolicyAdapter()
        let left = plugged(10, 1, leftKey)
        let right = plugged(20, 1, rightKey)
        var scene = snapshot(1, @[left, right], @[surface(1, 10), surface(2, 20)])
        adapter.reconcile(scene)
        let survivor = adapter.logicalOutput(10).get()
        let moved = adapter.logicalWindow(2, 1).get()

        scene.generation = 2
        scene.outputs = @[left]
        scene.surfaces[1].currentOutput = 0
        adapter.reconcile(scene)
        check adapter.model().window(moved).get().homeOutput == survivor
        # Its workspace is on the survivor, under the number it had.
        let number = if assigned: 4'u32 else: 1'u32
        check number in adapter.model().slots(survivor)
        check adapter.model().windowTagMask(moved) == tagForSlot(number)
        if restarted:
          adapter = restoreCheckpointPayload(adapter.checkpointPayload())

        scene.generation = 3
        # The one that comes is first in the list.
        scene.outputs = @[plugged(20, 2, rightKey), left]
        adapter.reconcile(scene)
        let model = adapter.model()
        let back = adapter.logicalOutput(20).get()
        check adapter.logicalOutput(10).get() == survivor
        check model.activeOutput == survivor
        check model.outputs[back].focusedWindow == nullWindowId
        check model.windowOrder.allIt(model.windows[it].homeOutput == survivor)
        check model.shownSlot(back) == (if assigned: 5'u32 else: 1'u32)
        check not model.viewOccupied(back, model.outputs[back].activeView)
        if assigned:
          check model.slots(survivor) == @[1'u32, 2, 3, 4, 6]
        model.validate()

  test "the monitor that stays keeps all windows wherever it is in the list":
    var adapter = initPolicyAdapter()
    let stays = plugged(20, 1, 0)
    var scene =
      snapshot(1, @[plugged(10, 1, 0), stays], @[surface(1, 10), surface(2, 20)])
    adapter.reconcile(scene)
    let survivor = adapter.logicalOutput(20).get()
    scene.generation = 2
    scene.outputs = @[plugged(30, 1, 0), stays]
    scene.activeOutput = 20
    for row in scene.surfaces.mitems:
      row.currentOutput = 0
    adapter.reconcile(scene)
    let model = adapter.model()
    check model.windowOrder.len == 2
    check model.windowOrder.allIt(model.windows[it].homeOutput == survivor)
    model.validate()

  test "after all monitors were away the first one has everything":
    for assigned in [true, false]:
      checkpoint("assigned=" & $assigned)
      let (leftKey, rightKey) =
        if assigned:
          (1'u64, 2'u64)
        else:
          (0'u64, 0'u64)
      var adapter =
        if assigned:
          initPolicyAdapter(assignedCandidate())
        else:
          initPolicyAdapter()
      var scene = snapshot(1, @[plugged(10, 1, leftKey)], @[surface(1, 10)])
      adapter.reconcile(scene)
      let window = adapter.logicalWindow(1, 1).get()
      scene.generation = 2
      scene.outputs = @[plugged(20, 2, rightKey)]
      scene.activeOutput = 20
      scene.surfaces[0].currentOutput = 0
      adapter.reconcile(scene)
      var model = adapter.model()
      let first = adapter.logicalOutput(20).get()
      check model.outputIds() == @[first]
      check model.activeOutput == first
      check model.window(window).get().homeOutput == first
      check model.viewOccupied(first, model.outputs[first].activeView)
      model.validate()

      scene.generation = 3
      scene.outputs.add(plugged(10, 3, leftKey))
      adapter.reconcile(scene)
      model = adapter.model()
      let second = adapter.logicalOutput(10).get()
      check model.activeOutput == first
      check model.window(window).get().homeOutput == first
      check not model.viewOccupied(second, model.outputs[second].activeView)
      model.validate()

  test "a monitor that goes and comes many times leaves no numbers behind":
    # Key 3 has no workspace of its own, so it opens a new one each time.
    for key in [0'u64, 2, 3]:
      checkpoint("key=" & $key)
      var adapter =
        if key == 0:
          initPolicyAdapter()
        else:
          initPolicyAdapter(assignedCandidate())
      let left = plugged(10, 1, (if key == 0: 0'u64 else: 1'u64))
      var scene = snapshot(1, @[left, plugged(20, 1, key)], @[surface(1, 10)])
      adapter.reconcile(scene)
      let survivor = adapter.logicalOutput(10).get()
      scene.generation = 2
      scene.outputs = @[left]
      adapter.reconcile(scene)
      let numbers = adapter.model().slots(survivor)
      for turn in 1'u64 .. 20'u64:
        scene.generation = 1 + turn * 2
        scene.outputs = @[left, plugged(20, 1 + turn, key)]
        adapter.reconcile(scene)
        if key == 3:
          check adapter.model().shownSlot(adapter.logicalOutput(20).get()) == 7
        inc scene.generation
        scene.outputs = @[left]
        adapter.reconcile(scene)
      let model = adapter.model()
      check model.slots(survivor) == numbers
      check model.views.len == numbers.len
      check model.tags.len == numbers.len

  test "with all nine shown or full a monitor still gets an empty workspace":
    let bounds = Rect(width: 1000, height: 700)
    var model = fullModel([1'u64, 1, 1, 1, 2, 2, 2, 2, 2])
    let left = model.addOutput(bounds, 1)
    model.ensureViewCount(left, 3)
    let right = model.addOutput(bounds, 2)
    model.ensureViewCount(right, 3)
    for number in 2 .. 9:
      let window = model.addWindow(left, focusableCapabilities(), SizeConstraints())
      model.placeWindowInViewSlot(window, left, number)
    # Workspace 1 has no window, but the survivor shows it.
    model.removeOutput(right, left)
    model.validate()
    check model.slots(left) == toSeq(1'u32 .. 9'u32)

    let back = model.addOutput(bounds, 2)
    model.ensureViewCount(back, 3)
    check model.shownSlot(back) == 10
    check model.slots(back) == @[10'u32]
    check model.slots(left) == toSeq(1'u32 .. 9'u32)
    model.validate()

    model.removeOutput(back, left)
    check model.tagIdForSlot(10) == nullTagId
    check model.slots(left) == toSeq(1'u32 .. 9'u32)
    model.validate()

  test "a monitor without a number of its own takes the highest empty one of nine":
    let bounds = Rect(width: 1000, height: 700)
    var model = fullModel([1'u64, 1, 1, 1, 1, 1, 1, 1, 1])
    let left = model.addOutput(bounds, 1)
    model.ensureViewCount(left, 3)
    let window = model.addWindow(left, focusableCapabilities(), SizeConstraints())
    model.placeWindowInViewSlot(window, left, 9)
    let other = model.addOutput(bounds, 2)
    model.ensureViewCount(other, 3)
    check model.slots(other) == @[8'u32]
    check model.slots(left) == @[1'u32, 2, 3, 4, 5, 6, 7, 9]
    model.validate()

  test "the workspace in use goes on where the windows go":
    for assigned in [true, false]:
      for alone in [true, false]:
        checkpoint("assigned=" & $assigned & " alone=" & $alone)
        let bounds = Rect(width: 1000, height: 700)
        var model =
          if assigned:
            fullModel([1'u64, 1, 1, 2, 2, 2])
          else:
            initPolicyModel()
        let stays = model.addOutput(bounds, 1)
        let goes = model.addOutput(bounds, 2)
        var own = nullWindowId
        if not alone:
          own = model.addWindow(stays, focusableCapabilities(), SizeConstraints())
          model.setFocus(stays, own)
        let before = model.shownSlot(stays)
        if not assigned:
          model.ensureViewCount(goes, 3)
          model.activateView(goes, model.profileViewForSlot(goes, 3))
        let used = model.shownSlot(goes)
        let first = model.addWindow(goes, focusableCapabilities(), SizeConstraints())
        let second = model.addWindow(goes, focusableCapabilities(), SizeConstraints())
        model.setFocus(goes, second)
        model.setFocus(goes, first)
        check used != before
        model.removeOutput(goes, stays)
        model.validate()
        check model.shownSlot(stays) == used
        check model.activeOutput == stays
        check model.outputs[stays].focusedWindow == first
        # What the survivor showed is hidden now and as it was.
        if not alone:
          check before in model.slots(stays)
          check own in model.outputs[stays].focusHistory
          check model.windowTagMask(own) == tagForSlot(before)

  test "a number both monitors have stays shown with the windows of both":
    let bounds = Rect(width: 1000, height: 700)
    var model = initPolicyModel()
    let stays = model.addOutput(bounds)
    let goes = model.addOutput(bounds)
    model.ensureViewCount(stays, 3)
    model.ensureViewCount(goes, 3)
    model.activateView(goes, model.profileViewForSlot(goes, 2))
    let window = model.addWindow(goes, focusableCapabilities(), SizeConstraints())
    model.setFocus(goes, window)
    model.removeOutput(goes, stays)
    model.validate()
    check model.slots(stays) == @[1'u32, 2, 3]
    check model.shownSlot(stays) == 2
    check model.outputs[stays].focusedWindow == window

  test "an empty workspace in use does not replace what the survivor shows":
    var model = fullModel([1'u64, 1, 1, 2, 2, 2])
    let bounds = Rect(width: 1000, height: 700)
    let stays = model.addOutput(bounds, 1)
    let goes = model.addOutput(bounds, 2)
    let window = model.addWindow(stays, focusableCapabilities(), SizeConstraints())
    model.setFocus(stays, window)
    model.setActiveOutput(goes)
    let before = model.shownSlot(stays)
    model.removeOutput(goes, stays)
    model.validate()
    check model.shownSlot(stays) == before
    check model.activeOutput == stays
    check model.outputs[stays].focusedWindow == window

  test "a monitor that was not in use changes nothing on the survivor":
    for occupied in [true, false]:
      checkpoint("occupied=" & $occupied)
      var model = fullModel([1'u64, 1, 1, 2, 2, 2])
      let bounds = Rect(width: 1000, height: 700)
      let stays = model.addOutput(bounds, 1)
      let goes = model.addOutput(bounds, 2)
      let other = model.addWindow(goes, focusableCapabilities(), SizeConstraints())
      model.setFocus(goes, other)
      var window = nullWindowId
      if occupied:
        window = model.addWindow(stays, focusableCapabilities(), SizeConstraints())
        model.setFocus(stays, window)
      model.setActiveOutput(stays)
      let before = model.shownSlot(stays)
      model.removeOutput(goes, stays)
      model.validate()
      check model.shownSlot(stays) == before
      check model.outputs[stays].focusedWindow == window

  test "a floating window stays inside the monitor it moves to":
    var model = initPolicyModel()
    let left = model.addOutput(Rect(width: 1000, height: 700))
    let right = model.addOutput(Rect(x: 1000, width: 2000, height: 1400))
    let window = model.addWindow(right, focusableCapabilities(), SizeConstraints())
    model.windows[window].floating = true
    model.windows[window].floatingGeometry =
      Rect(x: 2500, y: 900, width: 400, height: 300)
    model.removeOutput(right, left)
    check model.windows[window].floatingGeometry ==
      Rect(x: 300, y: 200, width: 400, height: 300)
    model.validate()
    model.updateOutput(left, Rect(x: 5000, width: 1000, height: 700))
    model.validate()

  test "an empty workspace with a frame layout goes with its monitor":
    var model = initPolicyModel()
    let left = model.addOutput(Rect(width: 1000, height: 700))
    let right = model.addOutput(Rect(x: 1000, width: 1000, height: 700))
    let view = model.addDynamicWorkspace(right)
    model.views[view].layout = LayoutMode.frameTree
    model.syncTabTrees()
    check view in model.tabTrees
    model.removeOutput(right, left)
    model.validate()

  test "a version 21 checkpoint that remembers an unplugged monitor is still read":
    # Written by the last Hagia of that version, with monitor 20 unplugged.
    const payload = staticRead("checkpoint_21.txt")
    var adapter = restoreCheckpointPayload(payload)
    let survivor = adapter.logicalOutput(10).get()
    let window = adapter.logicalWindow(2, 1).get()
    check adapter.model().slots(survivor) == @[1'u32, 2, 3, 4, 5, 6]
    adapter.reconcile(
      snapshot(
        3, @[plugged(10, 1, 1), plugged(20, 2, 2)], @[surface(1, 10), surface(2, 0)]
      )
    )
    check adapter.model().window(window).get().homeOutput == survivor
    check adapter.model().shownSlot(adapter.logicalOutput(20).get()) == 5
    adapter.model().validate()

proc restoringCandidate(): AuthorityCandidate =
  result = assignedCandidate()
  result.values.add(
    ProfileValue(key: "policy.restore-workspaces", encoded: "restore-workspaces #true")
  )

suite "workspaces that return with their output":
  test "both orders retain the workspace, window and column across a closed lid":
    for gone in [10'u64, 20'u64]:
      var adapter = initPolicyAdapter(restoringCandidate())
      var scene = assignedScene(1)
      let other = 30'u64 - gone
      let slot = if gone == 10: 2 else: 5
      scene.activeOutput = gone
      adapter.reconcile(scene)
      adapter.applyCause(workspaceAction(scene, slot))
      inc scene.generation
      scene.surfaces = @[surface(1, gone), surface(2, other)]
      adapter.reconcile(scene)
      let window = adapter.logicalWindow(1, 1).get()
      let stays = adapter.logicalWindow(2, 1).get()
      let column = adapter.model().windows[window].column
      let view = adapter.model().outputs[adapter.logicalOutput(gone).get()].activeView
      scene.activeOutput = other
      scene.outputs.keepItIf(it.output == other)
      scene.surfaces[0].currentOutput = 0
      inc scene.generation
      adapter.reconcile(scene)
      let survivor = adapter.logicalOutput(other).get()
      check adapter.model().slots(survivor) == toSeq(1'u32 .. 6'u32)
      check adapter.model().windows[window].homeOutput == survivor
      check adapter.model().shownSlot(survivor) == uint32(slot)
      adapter = restoreCheckpointPayload(adapter.checkpointPayload())
      # The snapshot still describes the picture on the surviving output.
      scene.surfaces[0].currentOutput = other
      scene.outputs.insert(plugged(gone, 2, gone div 10), 0)
      inc scene.generation
      adapter.reconcile(scene)
      let back = adapter.logicalOutput(gone).get()
      let model = adapter.model()
      check model.slots(adapter.logicalOutput(10).get()) == @[1'u32, 2, 3]
      check model.slots(adapter.logicalOutput(20).get()) == @[4'u32, 5, 6]
      check model.outputs[back].activeView == view
      check model.activeOutput == survivor
      check model.windows[stays].homeOutput == survivor
      check model.windows[window].homeOutput == back
      check model.windows[window].column == column
      check model.columns[column].homeOutput == back
      check model.windowTagMask(window) == tagForSlot(uint32(slot))
      model.validate()

  test "a login with only the dock has all numbers and starts on its own":
    var adapter = initPolicyAdapter(restoringCandidate())
    var scene = snapshot(1, @[plugged(20, 1, 2)], @[])
    adapter.reconcile(scene)
    let dock = adapter.logicalOutput(20).get()
    check adapter.model().slots(dock) == toSeq(1'u32 .. 6'u32)
    check adapter.model().shownSlot(dock) == 4
    scene.outputs.add(plugged(10, 1, 1))
    for turn in 1 .. 4:
      inc scene.generation
      adapter.reconcile(scene)
      check adapter.model().slots(dock) == @[4'u32, 5, 6]
      check adapter.model().slots(adapter.logicalOutput(10).get()) == @[1'u32, 2, 3]
      adapter.applyCause(workspaceAction(scene, 2))
      check adapter.model().activeOutput == adapter.logicalOutput(10).get()
      adapter.applyCause(workspaceAction(scene, 4))
      check adapter.model().activeOutput == dock
      scene.outputs.setLen(1)
      inc scene.generation
      adapter.reconcile(scene)
      check adapter.model().views.len == 6
      scene.outputs.add(plugged(10, uint64(turn + 1), 1))

  test "split only a mixed column and keep the hidden scratchpad on its workspace":
    var model = initPolicyAdapter(restoringCandidate()).model()
    let bounds = Rect(width: 1000, height: 700)
    let dock = model.addOutput(bounds, 2)
    let stays = model.addWindow(dock, focusableCapabilities(), SizeConstraints())
    let shared = model.windows[stays].column
    model.activateViewSlot(dock, 2)
    let moving = model.addWindow(dock, focusableCapabilities(), SizeConstraints())
    model.moveWindowToColumn(moving, shared)
    let hidden = model.addWindow(dock, focusableCapabilities(), SizeConstraints())
    model.moveWindowToScratchpad(hidden)
    model.setFocus(dock, moving)
    let panel = model.addOutput(bounds, 1)
    check model.columns[shared].windows == @[stays]
    check model.columns[model.windows[moving].column].homeOutput == panel
    check model.outputs[panel].focusedWindow == moving
    check moving notin model.outputs[dock].focusHistory
    check model.scratchpadRestore[hidden].output == panel
    model.restoreScratchpad(hidden)
    check model.windows[hidden].homeOutput == panel
    check model.windowTagMask(hidden) == tagForSlot(2)
    model.validate()

  test "before the restore setting an assigned profile keeps its old behaviour":
    var payload = parseJson(
      initPolicyAdapter(assignedCandidate()).checkpointPayload().dumpCheckpointJson()
    )
    payload["schema"] = %22
    payload["settings"].delete("restoreWorkspaces")
    check not restoreCheckpointPayload("HAGIA-POLICY-CHECKPOINT-22\n" & $payload)
      .model().settings.restoreWorkspaces

  test "restoration requires assignments and an explicit boolean":
    var candidate = restoringCandidate()
    candidate.values[^1].encoded = "restore-workspaces 1"
    expect DesktopProfileError:
      discard initPolicyAdapter(candidate)
    candidate = restoringCandidate()
    candidate.values = @[candidate.values[^1]]
    expect DesktopProfileError:
      discard initPolicyAdapter(candidate)

  test "a window tagged on both screens stays on the survivor with valid focus":
    var model = initPolicyAdapter(restoringCandidate()).model()
    let bounds = Rect(width: 1000, height: 700)
    let dock = model.addOutput(bounds, 2)
    model.activateViewSlot(dock, 2)
    let both = model.addWindow(dock, focusableCapabilities(), SizeConstraints())
    model.setFocus(dock, both)
    model.toggleFocusedWindowTagSlot(dock, 5)
    let panel = model.addOutput(bounds, 1)
    check model.shownSlot(panel) == 2
    check model.windows[both].homeOutput == dock
    check model.outputs[dock].focusedWindow == nullWindowId
    model.validate()
