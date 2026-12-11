import std/[json, options, strutils, unittest]
import policy/[actions, entity_store, projection, state]
import types/[actions, config_values, core, model, projection, session, wm_v1]
import sophia/[policy_adapter, policy_session]

proc edgeSession(): PolicySession =
  initPolicySession(
    initPolicyAdapter(
      AuthorityCandidate(
        authority: ProfileAuthority.policy,
        generation: 1,
        digest: repeat('e', 64),
        values: @[
          ProfileValue(key: "policy.outer-gap", encoded: "outer-gap 8"),
          ProfileValue(key: "policy.inner-gap", encoded: "inner-gap 8"),
        ],
      )
    )
  )

proc sceneFixture(): PolicySnapshot =
  result = PolicySnapshot(generation: 1, activeOutput: 10)
  result.outputs.add(
    SnapshotOutput(
      output: 10,
      generation: 1,
      width: 1600,
      height: 1000,
      workY: 32,
      workWidth: 1600,
      workHeight: 968,
      focusIndex: 1,
      focusGeneration: 1,
    )
  )
  for index in 1'u32 .. 3'u32:
    result.surfaces.add(
      SnapshotSurface(
        surfaceIndex: index,
        surfaceGeneration: 1,
        stateGeneration: 1,
        currentOutput: 10,
        capabilityBits: 31,
        width: 700,
        height: 900,
      )
    )

proc request(scene: PolicySnapshot, id: uint64, action: uint64): ProjectionRequest =
  ProjectionRequest(
    connectionEpoch: 1,
    requestId: id,
    sceneGeneration: scene.generation,
    policyGeneration: id,
    affectedOutputs: @[10'u64],
    cause: ProjectionCause(
      kind: (
        if action == 0: ProjectionCauseKind.sceneChanged else: ProjectionCauseKind.action
      ),
      activationSerial: id,
      action: action,
    ),
  )

proc echo(scene: var PolicySnapshot, projection: PolicyProjection) =
  # Sophia reports no current assignment or presentation bits for a known
  # surface omitted from the committed output placements.
  for surface in scene.surfaces.mitems:
    surface.currentOutput = 0
    surface.currentStateBits = 0
    surface.requestStateBits = 0
  for output in projection.outputs:
    scene.outputs[0].focusIndex = output.output.focusIndex
    scene.outputs[0].focusGeneration = output.output.focusGeneration
    for placement in output.placements:
      for surface in scene.surfaces.mitems:
        if surface.surfaceIndex == placement.surfaceIndex:
          surface.currentOutput = output.output.output
          surface.currentStateBits = placement.presentationBits
          surface.requestStateBits = placement.presentationBits
          surface.x = placement.x
          surface.y = placement.y
          surface.width = placement.width
          surface.height = placement.height
  inc scene.generation

proc step(
    session: var PolicySession,
    scene: var PolicySnapshot,
    id: var uint64,
    action: uint64 = 0,
): PolicyProjection =
  let req = scene.request(id, action)
  result = session.prepare(scene, req, id)
  session.settle(
    ProjectionOutcome(
      transaction: id,
      connectionEpoch: 1,
      requestId: id,
      sceneGeneration: scene.generation,
      kind: ProjectionOutcomeKind.committed,
    )
  )
  scene.echo(result)
  inc id

proc placement(projection: PolicyProjection, index: uint32): ProjectionPlacement =
  for value in projection.outputs[0].placements:
    if value.surfaceIndex == index:
      return value
  raise newException(ValueError, "missing placement")

proc translated(projection: PolicyProjection, index: uint32): bool =
  for group in projection.translationGroups:
    for member in group.members:
      if member.surfaceIndex == index:
        return true

proc maximizedIntent(session: PolicySession): bool =
  session.committedAdapter.model.window(WindowId(1)).get().maximized

suite "edge maximization follows scrolling focus":
  test "leaving restores strip geometry and returning restores edge presentation":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    let expanded = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    check expanded.placement(1).width == 1600
    check expanded.placement(1).y == 32
    check expanded.placement(1).height == 968
    check (expanded.placement(1).presentationBits and 2) != 0
    let moved = session.step(scene, id, PolicyAction.focusColumnNext.raw())
    check moved.outputs[0].output.focusIndex == 2
    check moved.placement(1).width < 1600
    check (moved.placement(1).presentationBits and 2) == 0
    check moved.translated(1)
    check moved.placement(2).x >= 0
    check moved.placement(2).x + moved.placement(2).width <= 1600
    check session.maximizedIntent()
    discard session.step(scene, id)
    check session.maximizedIntent()
    let returned = session.step(scene, id, PolicyAction.focusColumnPrevious.raw())
    check returned.outputs[0].output.focusIndex == 1
    check returned.placement(1).width == 1600
    check (returned.placement(1).presentationBits and 2) != 0

  test "suspended intent survives checkpoint restoration":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.toggleMaximized.raw())
    discard session.step(scene, id, PolicyAction.focusColumnNext.raw())
    session = initPolicySession(
      restoreCheckpointPayload(session.committedAdapter.checkpointPayload())
    )
    discard session.step(scene, id)
    check session.maximizedIntent()
    let returned = session.step(scene, id, PolicyAction.focusColumnPrevious.raw())
    check returned.placement(1).width == 1600
    check (returned.placement(1).presentationBits and 2) != 0

  test "rejecting navigation preserves the committed maximized presentation":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.toggleMaximized.raw())
    let before = session.committedAdapter.checkpointPayload()
    let req = scene.request(id, PolicyAction.focusColumnNext.raw())
    discard session.prepare(scene, req, id)
    session.settle(
      ProjectionOutcome(
        transaction: id,
        connectionEpoch: 1,
        requestId: id,
        sceneGeneration: scene.generation,
        kind: ProjectionOutcomeKind.rejectedInvalid,
      )
    )
    check session.committedAdapter.checkpointPayload() == before
    inc id
    let redraw = session.step(scene, id)
    check redraw.placement(1).width == 1600
    check session.maximizedIntent()

  test "column maximize and edge maximize retain distinct geometry":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.maximizeColumn.raw())
    let edges = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    check edges.placement(1).width == 1600
    let model = session.committedAdapter.model
    check not model.columns[model.window(WindowId(1)).get().column].fullWidth

  test "switching away to an empty workspace preserves edge intent on return":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.focusColumnNext.raw())
    let before =
      session.step(scene, id, PolicyAction.toggleMaximized.raw()).placement(2)
    let away = session.step(scene, id, PolicyAction.activateView2.raw())
    check away.outputs[0].placements.len == 0
    check scene.surfaces[1].currentOutput == 0
    discard session.step(scene, id)
    check session.committedAdapter.model.window(WindowId(2)).get().maximized
    let back = session.step(scene, id, PolicyAction.activateView1.raw()).placement(2)
    check (back.presentationBits and 2) != 0
    check before.width == 1600
    check back.width == before.width
    check back.height == before.height
    check back.requestedWidth == before.requestedWidth
    check back.requestedHeight == before.requestedHeight

  test "an external presentation change still clears active edge intent":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.toggleMaximized.raw())
    scene.surfaces[0].currentStateBits = 0
    scene.surfaces[0].requestStateBits = 0
    let restored = session.step(scene, id)
    check not session.maximizedIntent()
    check restored.placement(1).width < 1600

  test "legacy checkpoint preserves expansion while separating old combined modes":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    discard session.step(scene, id, PolicyAction.toggleMaximized.raw())
    var node =
      session.committedAdapter.checkpointPayload().split('\n', 1)[1].parseJson()
    node["schema"] = %14
    for surface in node["surfaces"]:
      surface.delete("presentedMaximized")
    node["columns"][0]["fullWidth"] = %true
    let restored = restoreCheckpointPayload("HAGIA-POLICY-CHECKPOINT-14\n" & $node)
    check restored.model.window(WindowId(1)).get().maximized
    check not restored.model
      .column(restored.model.window(WindowId(1)).get().column)
      .get().fullWidth
    session = initPolicySession(restored)
    let expanded = session.step(scene, id)
    check expanded.placement(1).width == 1600

  test "horizontal and vertical scrolling leave an expanded pane through normal geometry":
    for mode in [LayoutMode.scroller, LayoutMode.verticalScroller]:
      var model = initPolicyModel()
      let output = model.addOutput(Rect(x: -1600, y: 32, width: 1600, height: 968))
      var windows: seq[WindowId]
      for _ in 0 .. 2:
        windows.add(
          model.addWindow(
            output, WindowCapabilities(focusable: true), SizeConstraints()
          )
        )
        model.setFocus(output, windows[^1])
      model.setLayout(output, mode)
      model.setFocus(output, windows[0])
      model.applyAction(output, PolicyAction.toggleMaximized)
      let expanded = model.projectLayout([output], 8, 8)[0]
      model.rememberViewportOffset(output, expanded.viewportOffset, expanded.camera)
      model.focusColumnRelative(output, 1)
      let moved = model.projectLayout([output], 8, 8)[0]
      for placement in moved.placements:
        if placement.window == windows[0]:
          check not placement.maximized
          check placement.geometry != Rect(x: -1600, y: 32, width: 1600, height: 968)
        if placement.window == windows[1]:
          check placement.geometry.x >= -1600
          check placement.geometry.x + placement.geometry.width <= 0
          check placement.geometry.y >= 32
          check placement.geometry.y + placement.geometry.height <= 1000
      check model.window(windows[0]).get().maximized

  test "M suspends edge presentation and F restores it without replacing column width":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    let ordinary = session.step(scene, id).placement(1)
    discard session.step(scene, id, PolicyAction.toggleMaximized.raw())
    let column = session.step(scene, id, PolicyAction.maximizeColumn.raw())
    check column.placement(1).width < 1600
    check (column.placement(1).presentationBits and 2) == 0
    check session.maximizedIntent()
    let edges = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    check edges.placement(1).width == 1600
    let restored = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    check restored.placement(1).width == ordinary.width
    check not session.maximizedIntent()

  test "F hides neighbors and M restores them without retained hidden motion":
    var session = edgeSession()
    var scene = sceneFixture()
    var id = 1'u64
    let ordinary = session.step(scene, id)
    let expanded = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    check expanded.outputs[0].placements[^1].surfaceIndex == 1
    let column = session.step(scene, id, PolicyAction.maximizeColumn.raw())
    check expanded.outputs[0].placements.len == 1
    check expanded.translationGroups.len == 0
    check session.committedAdapter.model.windowIds().len == 3
    let pane = column.placement(1)
    check column.outputs[0].placements.len == 3
    check column.placement(2).x >= pane.x + pane.width
    check column.outputs[0].placements[^1].surfaceIndex == 1
    check pane.x > 0
    check pane.x + pane.width < 1600
    check pane.presentationBits == 0
    check column.translated(1)
    let redraw = session.step(scene, id)
    check redraw.outputs[0].placements[^1].surfaceIndex == 1
    let neighbor = session.step(scene, id, PolicyAction.focusColumnNext.raw())
    check neighbor.outputs[0].output.focusIndex == 2
    check neighbor.placement(2).x >= 0
    check neighbor.placement(2).x + neighbor.placement(2).width <= 1600
    check neighbor.outputs[0].placements[0].surfaceIndex == 1
    let returned = session.step(scene, id, PolicyAction.focusColumnPrevious.raw())
    check returned.outputs[0].placements[^1].surfaceIndex == 1
    # Clear M, then retained F intent: ordinary ordering must come back.
    discard session.step(scene, id, PolicyAction.maximizeColumn.raw())
    let restored = session.step(scene, id, PolicyAction.toggleMaximized.raw())
    for index, placement in ordinary.outputs[0].placements:
      check restored.outputs[0].placements[index].surfaceIndex == placement.surfaceIndex

  test "direct M raises the focused column in either scrolling axis":
    for mode in [LayoutMode.scroller, LayoutMode.verticalScroller]:
      var model = initPolicyModel()
      let output = model.addOutput(Rect(x: -1600, y: 32, width: 1600, height: 968))
      var windows: seq[WindowId]
      for _ in 0 .. 2:
        windows.add(
          model.addWindow(
            output, WindowCapabilities(focusable: true), SizeConstraints()
          )
        )
        model.setFocus(output, windows[^1])
      model.setLayout(output, mode)
      for focused in windows:
        model.setFocus(output, focused)
        model.applyAction(output, PolicyAction.maximizeColumn)
        let projected = model.projectLayout([output], 8, 8)[0]
        check projected.placements[^1].window == focused
        check not projected.placements[^1].maximized
        model.applyAction(output, PolicyAction.maximizeColumn)
