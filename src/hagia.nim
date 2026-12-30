import std/options
import std/os
import std/strutils

import config/migration
import config/policy_endpoint
import config/policy_environment
import config/profile
import types/config_values
import types/policy_environment
when not defined(sophiaPolicy9p):
  import types/observability
  import observability
import types/session
import
  sophia/
    [policy_adapter, policy_checkpoint, policy_session, policy_trace, wm_file_client]

proc option(arguments: openArray[string], name: string): string =
  let prefix = "--" & name & "="
  for argument in arguments:
    if argument.startsWith(prefix):
      return argument[prefix.len .. ^1]

const usage = """hagia — reference window manager for the Sophia display server

usage:
  hagia [--9p-socket=PATH] [--config=PATH]
                                          run the selected policy session
  hagia config check [--config=PATH]      validate a desktop profile
  hagia config init [--config=PATH]       seed the default profile, never
                                          overwriting an existing one
  hagia config print-effective [--config=PATH]
                                          print the fully expanded profile
  hagia config migrate-triad --input=PATH --output-dir=ABSOLUTE_PATH
                                          translate a Triad configuration
  hagia config check-environment-contract
                                          print the supported Sophia WM
                                          policy environment contract
  hagia dump-checkpoint PATH              print a checkpoint or state dump
  hagia replay TRACE [--checkpoint=PATH]  re-run a recorded session offline
  hagia --help                            this text

signals:
  SIGHUP   checkpoint and hand over to a rebuilt binary
  SIGUSR1  write the committed model to $HAGIA_POLICY_DUMP
  SIGTERM, SIGINT
           close the session at the next wait and exit 0

common environment:
  SOPHIA_WM_9P_SOCKET       session-owned 9P WM socket
  SOPHIA_WM_POLICY_CHECKPOINT
                            private checkpoint path (Sophia sets this;
                            legacy HAGIA_POLICY_CHECKPOINT when unset)
  HAGIA_LOG_LEVEL           debug | info | warn | error, default info
  HAGIA_EVIDENCE_NDJSON     absolute path for the evidence stream
  HAGIA_POLICY_DUMP         where SIGUSR1 writes state
  HAGIA_POLICY_TRACE        record a replayable session trace

docs/environment.md documents every variable, including fault injection."""

proc run(arguments: seq[string]) =
  when defined(sophiaPolicy9p):
    if arguments.len != 0:
      raise newException(ValueError, "private WM launch cannot select arguments")
  if arguments.len >= 1 and arguments[0] in ["--help", "-h", "help"]:
    stdout.write(usage & "\n")
    return

  if arguments.len >= 2 and arguments[0] == "config":
    let configPath = arguments.option("config")
    case arguments[1]
    of "check":
      let profile = loadDesktopProfile(configPath)
      discard initPolicyAdapter(profile.candidates[ProfileAuthority.policy])
      stdout.writeLine(
        "ok generation=" & $profile.generation & " digest=" & profile.digest
      )
    of "init":
      # Seed-if-absent, never overwrite. Validation is the load-back: a write
      # that cannot be loaded must not report success.
      let (path, installed) = initDesktopProfile(configPath)
      if installed:
        let profile = loadDesktopProfile(path)
        stdout.writeLine(
          "installed " & path & " generation=" & $profile.generation & " digest=" &
            profile.digest
        )
      else:
        stdout.writeLine("left existing " & path)
    of "print-effective":
      stdout.write(loadDesktopProfile(configPath).effectiveProfile())
    of "check-environment-contract":
      # A capability probe: no profile, socket, or session is touched, so an
      # installer can refuse a binary that predates the generic names.
      stdout.writeLine(policyEnvironmentContract())
    of "migrate-triad":
      let inputPath = arguments.option("input")
      let outputDirectory = arguments.option("output-dir")
      let report = writeMigration(inputPath, outputDirectory)
      stdout.writeLine(
        "migrated settings=" & $report.items.len & " physical-bindings=" &
          $report.physicalBindingCount() & " output=" & outputDirectory
      )
    else:
      raise newException(
        ValueError,
        "usage: hagia config check|print-effective|init [--config=PATH]\n" &
          "       hagia config migrate-triad --input=PATH --output-dir=ABSOLUTE_PATH\n" &
          "       hagia config check-environment-contract",
      )
    return

  if arguments.len >= 1 and arguments[0] == "dump-checkpoint":
    # The checkpoint is a private, stable-ID-ordered DTO, not a portable
    # configuration format. Printing it is the only way to see what a running
    # or restored Hagia actually believes without writing Nim against the
    # loader.
    if arguments.len != 2:
      raise newException(ValueError, "usage: hagia dump-checkpoint PATH")
    let dumped = loadPolicyCheckpoint(arguments[1])
    if dumped.isNone:
      raise newException(ValueError, "no checkpoint at " & arguments[1])
    stdout.writeLine(dumped.get().checkpointPayload().dumpCheckpointJson())
    return

  if arguments.len >= 1 and arguments[0] == "replay":
    # Offline. The reducer is pure, so a recorded snapshot and request replay to
    # the same projection without a compositor, a session, or hardware. This is
    # how a live bug becomes something reproducible.
    if arguments.len < 2:
      raise newException(ValueError, "usage: hagia replay TRACE [--checkpoint=PATH]")
    let checkpoint = arguments.option("checkpoint")
    var session =
      if checkpoint.len > 0:
        let restored = loadPolicyCheckpoint(checkpoint)
        if restored.isNone:
          raise newException(ValueError, "no checkpoint at " & checkpoint)
        initPolicySession(restored.get())
      else:
        initPolicySession()
    var cycle = 0
    for entry in readTrace(arguments[1]):
      inc cycle
      for receipt in entry.presentationReceipts:
        session.receivePresentationReceipt(receipt)
      # Restored before the reduction, so each Action means what it meant live.
      session.setActionLifecycle(entry.actionLifecycle)
      session.setHeldCapture(entry.heldCapture)
      let projection = session.prepare(entry.snapshot, entry.request, entry.transaction)
      var presented = "none"
      if projection.presentation.isSome and projection.presentation.get().outputs.len > 0:
        presented = $projection.presentation.get().outputs[0].mode
      stdout.writeLine(
        "cycle=" & $cycle & " request=" & $entry.request.requestId & " outputs=" &
          $projection.outputs.len & " active=" & $projection.activeOutput &
          " presentation=" & presented
      )
      session.settle(
        ProjectionOutcome(
          kind: ProjectionOutcomeKind.committed,
          connectionEpoch: entry.request.connectionEpoch,
          requestId: entry.request.requestId,
          transaction: entry.transaction,
          sceneGeneration: entry.snapshot.generation,
        )
      )
    stdout.writeLine("replayed cycles=" & $cycle)
    return

  if existsEnv("SOPHIA_WM_SOCKET"):
    raise newException(
      ValueError, "SOPHIA_WM_SOCKET is unsupported; use SOPHIA_WM_9P_SOCKET"
    )
  let endpoint = selectPolicyEndpoint(arguments, getEnv("SOPHIA_WM_9P_SOCKET"))
  when defined(sophiaPolicy9p):
    when not defined(sophiaPrivateWm):
      {.error: "the private policy file requires sophiaPrivateWm".}
    if endpoint.path.len != 0 or existsEnv("SOPHIA_WM_9P_SOCKET"):
      raise newException(ValueError, "private WM launch cannot select a socket path")
    for name in policyEnvironmentNames:
      if existsEnv(name.sophia) or existsEnv(name.legacy):
        raise newException(ValueError, "private WM launch cannot select policy files")
    runPrivatePolicySession()
  else:
    let explicitConfig = arguments.option("config")
    let candidatePath = policyCandidateEnvironment.resolvedValue()
    if candidatePath.len > 0 and explicitConfig.len > 0:
      raise newException(
        ValueError, "hagia: --config cannot replace Sophia's staged policy candidate"
      )
    # Installed startup receives only Sophia's immutable, already partitioned
    # policy candidate. Standalone development retains the compiled/profile path.
    let candidate =
      if candidatePath.len > 0:
        loadAuthorityCandidate(candidatePath, ProfileAuthority.policy)
      else:
        loadDesktopProfile(explicitConfig).candidates[ProfileAuthority.policy]
    operationalLog(OperationalLevel.info, "configuration", "validated")
    recordEvidence(
      EvidenceEvent(
        kind: EvidenceKind.configuration,
        event: "desktop_profile",
        generation: candidate.generation,
        status: "validated",
        digest: candidate.digest,
      )
    )
    when defined(sophiaPrivateWm):
      if endpoint.path.len != 0 or existsEnv("SOPHIA_WM_9P_SOCKET") or arguments.len != 0:
        raise newException(ValueError, "private WM launch cannot select a socket path")
    else:
      endpoint.requirePolicyEndpoint()
    let profileActivation = profileActivationRequired(
      policyProfileActivationEnvironment.resolvedValue(), candidatePath
    )
    runFilePolicySession(endpoint.path, candidate, profileActivation)

try:
  run(commandLineParams())
except CatchableError as error:
  stderr.writeLine("hagia: " & error.msg)
  quit(1)
