import std/[posix, unittest]
import sophia/policy_signals

## The stop handler in process: the wake pipe's descriptor flags and what a
## real SIGTERM does. The binary-level stop paths are in `tgraceful_stop`.

proc openDescriptors(): seq[cint] =
  ## New descriptors take the lowest free numbers, so a low range holds them all.
  for fd in 0.cint ..< 1024:
    if fcntl(fd, F_GETFD) >= 0:
      result.add(fd)

let initial = openDescriptors()

proc pipeDescriptors(): seq[cint] =
  ## Everything opened since the start. The test is single-threaded and opens
  ## only the pipe, so a second pipe or a leak shows here too.
  for fd in openDescriptors():
    if fd notin initial:
      result.add(fd)

suite "stop signal installation":
  test "the wake pipe is nonblocking and close-on-exec at both ends":
    check stopWakeFd() == -1
    installStopSignals()
    let descriptors = pipeDescriptors()
    check descriptors.len == 2
    check stopWakeFd() in descriptors
    for descriptor in descriptors:
      check (fcntl(descriptor, F_GETFL) and O_NONBLOCK) != 0
      check (fcntl(descriptor, F_GETFD) and FD_CLOEXEC) != 0

  test "installing again keeps the one pipe":
    let before = stopWakeFd()
    installStopSignals()
    check stopWakeFd() == before
    check pipeDescriptors().len == 2

  test "SIGTERM records a stop and wakes the pipe":
    requireRunning()
    check posix.raise(SIGTERM) == 0
    var ready = TPollfd(fd: stopWakeFd(), events: POLLIN)
    check posix.poll(addr ready, Tnfds(1), 0) == 1
    expect StopRequestedError:
      requireRunning()
    try:
      requireRunning()
    except StopRequestedError as stop:
      check stop.msg == "stop requested by SIGTERM"
