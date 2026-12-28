suite "output return focus custody":
  test "return removes migrated windows from the fallback focus history":
    for migratedIsFocused in [false, true]:
      var model = initPolicyModel()
      let fallback = model.addOutput(Rect(width: 1000, height: 700))
      let returning = model.addOutput(Rect(x: 1000, width: 1000, height: 700))
      let stationary =
        model.addWindow(fallback, focusableCapabilities(), SizeConstraints())
      let migrated =
        model.addWindow(returning, focusableCapabilities(), SizeConstraints())
      model.setFocus(returning, migrated)
      discard model.removeOutput(returning, fallback)
      model.setFocus(fallback, stationary)
      model.setFocus(fallback, migrated)
      if not migratedIsFocused:
        model.setFocus(fallback, stationary)
      let stationaryHistory =
        model.outputs[fallback].focusHistory.filterIt(it != migrated)
      model.validate()

      model.restoreOutput(returning, Rect(x: 1000, width: 1000, height: 700))

      check model.outputs[fallback].focusHistory == stationaryHistory
      check model.outputs[fallback].focusedWindow ==
        (if migratedIsFocused: nullWindowId else: stationary)
      check model.outputs[returning].focusedWindow == migrated
      check model.window(migrated).get().homeOutput == returning
      model.validate()

  test "hidden migrated window can return after a checkpoint restart":
    for restarted in [false, true]:
      var adapter = initPolicyAdapter(assignedCandidate())
      let left = SnapshotOutput(
        output: 10, generation: 1, policyKey: 1, width: 1000, height: 700
      )
      let right = SnapshotOutput(
        output: 20, generation: 1, policyKey: 2, width: 1000, height: 700
      )
      var scene = snapshot(1, @[left, right], @[surface(1, 10), surface(2, 20)])
      scene.outputs[0].focusIndex = 1
      scene.outputs[0].focusGeneration = 1
      scene.outputs[1].focusIndex = 2
      scene.outputs[1].focusGeneration = 1
      adapter.reconcile(scene)
      let original = adapter.logicalWindow(1, 1).get()
      let returning = adapter.logicalWindow(2, 1).get()
      let owner = adapter.logicalOutput(20).get()

      scene.generation = 2
      scene.outputs.setLen(1)
      scene.outputs[0].focusIndex = 2
      scene.surfaces[1].currentOutput = 10
      adapter.reconcile(scene)
      adapter.applyCause(workspaceAction(scene, 4))
      scene.generation = 3
      scene.surfaces[0].currentOutput = 0
      adapter.reconcile(scene)
      adapter.applyCause(workspaceAction(scene, 1))
      scene.generation = 4
      scene.surfaces[0].currentOutput = 10
      scene.surfaces[1].currentOutput = 0
      scene.outputs[0].focusIndex = 1
      adapter.reconcile(scene)
      let fallback = adapter.logicalOutput(10).get()
      check returning in adapter.model().outputs[fallback].focusHistory
      if restarted:
        adapter = restoreCheckpointPayload(adapter.checkpointPayload())

      scene.generation = 5
      var returned = right
      returned.generation = 2
      scene.outputs.add(returned)
      # Hidden windows have no committed placement. The restored affinity,
      # rather than a current placement on the fallback, chooses their home.
      scene.surfaces[1].currentOutput = 0
      adapter.reconcile(scene)

      check adapter.logicalWindow(1, 1).get() == original
      check adapter.logicalWindow(2, 1).get() == returning
      check adapter.model().window(returning).get().homeOutput == owner
      check returning notin
        adapter.model().outputs[adapter.logicalOutput(10).get()].focusHistory
      adapter.model().validate()

  test "the first of two monitors returns with its window and the focus it had":
    # What happened to the focused window while its monitor was away.
    for gone in ["kept", "closed", "closed with the return", "moved"]:
      checkpoint(gone)
      var adapter = initPolicyAdapter(assignedCandidate())
      var left =
        SnapshotOutput(output: 1, generation: 1, policyKey: 1, width: 1000, height: 700)
      var right =
        SnapshotOutput(output: 2, generation: 1, policyKey: 2, width: 1000, height: 700)
      left.focusIndex = 1
      left.focusGeneration = 1
      var scene = snapshot(1, @[left, right], @[surface(1, 1)])
      adapter.reconcile(scene)
      let leftOwner = adapter.logicalOutput(1).get()
      let rightOwner = adapter.logicalOutput(2).get()
      let window = adapter.logicalWindow(1, 1).get()

      # Alone, the right monitor takes the number the left one had.
      scene.generation = 2
      right.output = 1
      right.generation = 2
      scene.outputs = @[right]
      scene.surfaces[0].currentOutput = 0
      adapter.reconcile(scene)
      check adapter.logicalOutput(1).get() == rightOwner
      case gone
      of "closed":
        scene.generation = 3
        scene.surfaces.setLen(0)
        adapter.reconcile(scene)
      of "moved":
        # Its workspace is shown there, and the window sent to one of the
        # monitor that stayed.
        var show = workspaceAction(scene, 1)
        show.affectedOutputs = @[1'u64]
        adapter.applyCause(show)
        scene.generation = 3
        scene.surfaces[0].currentOutput = 1
        scene.outputs[0].focusIndex = 1
        scene.outputs[0].focusGeneration = 1
        adapter.reconcile(scene)
        var move = workspaceAction(scene, 4)
        move.affectedOutputs = @[1'u64]
        move.cause.action = 4.moveToViewAction().raw()
        adapter.applyCause(move)
        scene.surfaces[0].currentOutput = 0
        scene.outputs[0].focusIndex = 0
        scene.outputs[0].focusGeneration = 0
      else:
        discard

      scene.generation = 4
      left.generation = 3
      left.focusIndex = 0
      left.focusGeneration = 0
      right.output = 2
      scene.outputs = @[left, right]
      if gone == "closed with the return":
        scene.surfaces.setLen(0)
      adapter.reconcile(scene)

      let model = adapter.model()
      check adapter.logicalOutput(1).get() == leftOwner
      check adapter.logicalOutput(2).get() == rightOwner
      check model.outputs[leftOwner].focusedWindow ==
        (if gone == "kept": window else: nullWindowId)
      check model.window(window).isSome == (gone in ["kept", "moved"])
      if gone == "moved":
        check window notin model.outputs[leftOwner].focusHistory
      model.validate()

  test "a window sent to a workspace while a monitor is away returns with it":
    # The window's own workspace, the one it is sent to, and that one's monitor.
    for (index, target, key) in [(1'u32, 4, 2'u64), (2'u32, 2, 1'u64)]:
      var adapter = initPolicyAdapter(assignedCandidate())
      let left =
        SnapshotOutput(output: 1, generation: 1, policyKey: 1, width: 1000, height: 700)
      var right =
        SnapshotOutput(output: 2, generation: 1, policyKey: 2, width: 1000, height: 700)
      # A second window shares each monitor, so none is alone by accident.
      var scene = snapshot(
        1, @[left, right], @[surface(1, 1), surface(2, 2), surface(3, 1), surface(4, 2)]
      )
      adapter.reconcile(scene)
      let window = adapter.logicalWindow(index, 1).get()

      scene.generation = 2
      scene.outputs = @[right]
      scene.activeOutput = 2
      for row in scene.surfaces.mitems:
        row.currentOutput = 0
      adapter.reconcile(scene)
      var show = workspaceAction(scene, (if index == 1: 1 else: 4))
      show.affectedOutputs = @[2'u64]
      adapter.applyCause(show)
      scene.generation = 3
      scene.outputs[0].focusIndex = index
      scene.outputs[0].focusGeneration = 1
      adapter.reconcile(scene)
      var move = show
      move.sceneGeneration = 3
      move.cause.action = target.moveToViewAction().raw()
      adapter.applyCause(move)

      scene.generation = 4
      right.focusIndex = 0
      right.focusGeneration = 0
      var back = left
      back.generation = 2
      scene.outputs = @[back, right]
      scene.activeOutput = 1
      adapter.reconcile(scene)
      let model = adapter.model()
      let owner = adapter.logicalOutput(key).get()
      check model.window(window).get().homeOutput == owner
      check model.outputs[owner].views.anyIt(
        model.windowTagIds(window).intersects(model.viewTagIds(it))
      )
      model.validate()
