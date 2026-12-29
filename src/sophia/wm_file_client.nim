import std/[options, os]
import ../config/policy_candidate
import ../types/config_values
import ../types/observability
import ../observability
import ./[policy_loop, policy_signals, policy_transport, policy_wire, wm_file_wire]

when defined(sophiaPrivateWm):
  import std/[net, nativesockets]

proc policySocket(path: string, authFd: cint): auto =
  when defined(sophiaPrivateWm):
    let fd = getEnv("PROBE_ROLE_FD").launchAuthenticationFd()
    if path.len != 0 or authFd < 3 or authFd == fd:
      fail("private WM launch needs two distinct streams")
    let handle = SocketHandle(fd)
    if not setInheritable(handle, false):
      fail("cannot protect the WM stream across exec")
    newSocket(handle, AF_UNIX, SOCK_STREAM, IPPROTO_IP)
  else:
    path.connectWhenReady()

proc runFilePolicySession*(
    path: string, candidate: AuthorityCandidate, profileActivation: bool
) =
  ## Only the selected endpoint is connected. Discovery/admission belongs to
  ## fileWire; profile activation and policy settlement use the shared loop.
  ## A stop signal is an ordinary return once the session has closed.
  installStopSignals()
  let settings = candidate.policyCandidateSettings()
  let authFd =
    if existsEnv("SOPHIA_LAUNCH_AUTH_FD"):
      getEnv("SOPHIA_LAUNCH_AUTH_FD").launchAuthenticationFd()
    else:
      -1.cint
  try:
    let wire = path.policySocket(authFd).fileWire(
        requestProfileActivation = profileActivation,
        requestPointerFocus = settings.focusFollowsMouse,
        requestOutputAssignments = settings.workspaceAssignments.len > 0,
        launchAuthFd = authFd,
      )
    try:
      if profileActivation:
        wire.runActivatedPolicy(candidate)
      else:
        wire.runPolicySession(true, some(candidate))
    finally:
      wire.close()
  except StopRequestedError as stop:
    operationalLog(OperationalLevel.info, "session", "stopped", stop.msg)
    recordEvidence(
      EvidenceEvent(kind: EvidenceKind.connection, event: "stop", status: "stopped")
    )
