# Environment

Every environment variable Hagia reads, what it does, and who sets it. Sophia
sets the selected endpoint and profile/checkpoint paths in an installed session;
the remaining variables primarily support development and debugging.

## Set by Sophia in an installed session

You do not set these by hand for a real desktop. Sophia's session passes them
when it launches Hagia into its protection domain
(`crates/sophia-session/src/live_session/wm/public_policy.rs`). They are listed
because you will see them in a process listing and because standalone
development sometimes needs one.

| Variable | Meaning |
| --- | --- |
| `SOPHIA_WM_SOCKET` | Retired. Any presence, including an empty value, refuses session startup. `--socket` is also refused. |
| `SOPHIA_WM_9P_SOCKET` | Path to the session-owned direct 9P2000.L WM file socket. `--9p-socket=PATH` is the standalone equivalent. This selects only the WM role; Hagia does not connect an output-authority endpoint. |
| `SOPHIA_LAUNCH_AUTH_FD` | Decimal descriptor of Session's provisioned launch relay. The SDK authenticates the WM connection through this relay before opening role files. Empty, malformed, standard-I/O and aliased descriptors refuse. The number conveys no authority without the inherited channel. |
| `SOPHIA_WM_POLICY_CANDIDATE` | Path to the read-only policy authority slice Sophia has already staged and validated. When non-empty, it replaces profile discovery entirely, and passing `--config` as well is refused. |
| `SOPHIA_WM_POLICY_CHECKPOINT` | Path to the private read-write policy checkpoint. Hagia uses the path as given and assumes no file name. Written atomically after every committed cycle, owner-only, bounded. Empty or unset disables checkpointing, which also disables `SIGHUP` reload. |
| `SOPHIA_WM_POLICY_PROFILE_ACTIVATION` | Empty runs an ordinary session. `required` runs the profile-activated path and demands a policy candidate. Any other value is a startup error. |

Sophia releases before the rename export `HAGIA_POLICY_CANDIDATE`,
`HAGIA_POLICY_CHECKPOINT` and `HAGIA_POLICY_PROFILE_ACTIVATION` instead, and
Hagia still accepts them. Precedence is by presence, decided per variable in
`src/config/policy_environment.nim`:

- a set `SOPHIA_WM_POLICY_*` name is used, even when its value is empty, so a
  current Sophia's explicit empty value is never replaced by a legacy value;
- only when the `SOPHIA_WM_POLICY_*` name is unset is the `HAGIA_POLICY_*` name
  read;
- when both are set to different values the `SOPHIA_WM_POLICY_*` name wins and
  Hagia logs one `environment conflict` warning; it does not fail; and
- when neither is set the value is empty, which behaves as before.

`hagia config check-environment-contract` prints one versioned line naming the
variables this binary reads, built from the same names the readers use, so an
installer can refuse an older binary before relying on the generic names. It
opens no profile, socket or session:

```text
hagia_environment_contract schema=1 wm_policy=sophia-wm-policy-v1 names=SOPHIA_WM_POLICY_CHECKPOINT,SOPHIA_WM_POLICY_CANDIDATE,SOPHIA_WM_POLICY_PROFILE_ACTIVATION legacy=HAGIA_POLICY_CHECKPOINT,HAGIA_POLICY_CANDIDATE,HAGIA_POLICY_PROFILE_ACTIVATION precedence=presence
```

A binary that predates the probe refuses the subcommand with a usage error and
a non-zero exit.

A nonempty file endpoint is required for a session. `--9p-socket=PATH`
overrides `SOPHIA_WM_9P_SOCKET`; an explicitly empty path refuses. Old IPC
selection refuses even alongside a valid file endpoint. Offline configuration,
replay and checkpoint commands do not open either endpoint.

Sophia must select the WM file transport when launching this binary. The SDK
negotiates capabilities within that admitted connection; it never falls back.
The SDK owns the afid conversation and hands the admitted root directly to its
WM session without another version or attach. Authentication failure closes
both transports. The launch relay remains open, marked close-on-exec, until
session teardown. A fresh supervised process authenticates again with fresh
launch custody. When the variable is absent, the raw attach remains available
for supplied-admission export fixtures; a production Session requiring an afid
refuses it. This is not an authentication fallback.
Candidate settings are validated before connecting, so a bad profile may exit
before the Session receives a hello. Full installed-session acceptance is a
separate gate from the supplied-stream export tests.

## Configuration discovery

| Variable | Default | Meaning |
| --- | --- | --- |
| `XDG_CONFIG_HOME` | `~/.config` | Root of profile discovery. The search order is `--config=PATH` (absolute), then `$XDG_CONFIG_HOME/hagia/config.kdl`, then `~/.config/hagia/config.kdl`, then `/etc/hagia/config.kdl`, then the compiled fallback that `examples/config/default.kdl` mirrors exactly. `hagia config init` seeds the user location with that default — once, never overwriting. |

## Observability

| Variable | Default | Meaning |
| --- | --- | --- |
| `HAGIA_LOG_LEVEL` | `info` | `debug`, `info`, `warn`/`warning`, or `error`/`failure`. Unrecognised values fall back to `info`. Goes to stdout, which in a supervised session belongs to Sophia's capture. |
| `HAGIA_EVIDENCE_NDJSON` | unset, off | Absolute path to the structured evidence stream. A relative path is a startup error. Created owner-only, rotates at 1 MiB keeping four files. Schema 2 records name the event and carry a sequence number. |

## Development and debugging

| Variable | Default | Meaning |
| --- | --- | --- |
| `HAGIA_POLICY_DUMP` | unset | Where `SIGUSR1` writes the committed model. Read-only; the dump reuses the checkpoint format, so `hagia dump-checkpoint` prints it. Without this, a `SIGUSR1` is logged and refused. |
| `HAGIA_POLICY_TRACE` | unset | Append a JSONL trace of every `(snapshot, request, transaction)` the session answers. Replay it offline with `hagia replay`. Recording happens before the reduction, so a trace carries inputs rather than conclusions. |

### Fault injection

Deterministic crash injection for recovery testing, used by the conformance
corpus. Inert unless both `_AFTER` and `_MARKER` are set, and the marker makes
one supervised replacement the maximum effect.

| Variable | Default | Meaning |
| --- | --- | --- |
| `HAGIA_POLICY_FAULT_AFTER` | unset | Phase to exit at: `configuration_installed`, `snapshot_received`, `projection_prepared`, `outcome_received`, or `checkpoint_saved`. |
| `HAGIA_POLICY_FAULT_MARKER` | unset | Marker file path. If it already exists the hook is spent, so a supervisor cannot be driven into a crash loop. |
| `HAGIA_POLICY_FAULT_OCCURRENCE` | `1` | Which arrival at the phase actually exits. |
| `HAGIA_POLICY_FAULT_DELAY_MSEC` | `0` | Sleep before exiting, for racing the supervisor deliberately. |

The process exits with code 70 and logs `fault_injected`.

## Signals

Not environment, but the same surface. See `README.md`.

| Signal | Effect |
| --- | --- |
| `SIGHUP` | Save the checkpoint at the next committed cycle and exit, so Sophia restarts a rebuilt binary and the next generation restores. Refused with a warning when no checkpoint path is set (`SOPHIA_WM_POLICY_CHECKPOINT`, or legacy `HAGIA_POLICY_CHECKPOINT`), because exiting would drop the session rather than reload it. |
| `SIGUSR1` | Write the committed model to `HAGIA_POLICY_DUMP`. Read-only. |
| `SIGTERM`, `SIGINT` | Stop at the next wait: close the session, log `stopped` and exit 0. A candidate in flight is discarded and never replayed, a new submission or cycle is never begun, and the checkpoint keeps the last committed cycle. Handled from before the socket is connected, so the stop also works when Hagia is a PID namespace init. |

## Tooling

These are read by scripts, not by `src/`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `SOPHIA_ROOT` | none | A Sophia checkout. Required by `nimble exportProof` only. |
| `HAGIA_ALLOY`, `HAGIA_Z3` | `alloy`, `z3` | Model checkers for `nimble verify`. Alloy is pinned to 6.2.0; Z3 admits the known-good list in `tools/check_foundation_models.sh` (4.16.0, 5.1.0, 5.3.3), grown by verifying the expected results under a new version. |
| `HAGIA_TLA2TOOLS_JAR` | under `~/src/Specula/lib/` | TLC jar for the profile lifecycle model. |
| `HAGIA_SPECULA_ROOT` | `~/src/Specula` | Where the TLA+ tooling lives. |
| `HAGIA_TLC_WORKERS` | `auto` | TLC worker count. |

### Running `nimble verify` on other systems

The targets are Linux, Darwin (macOS and PureDarwin), FreeBSD, OpenBSD, NetBSD,
DragonFly and Redox. The scripts probe for a command and never ask which system
they are on. Linux keeps the commands it always used:

| First choice | Then | If none |
| --- | --- | --- |
| `nproc` | `getconf _NPROCESSORS_ONLN` | one job |
| `make`, if it is GNU make | `gmake` | stop |
| `sha256sum` | `sha256`, `shasum -a 256` | stop |
| `timeout` | `gtimeout`, a `perl` alarm | stop; a model never runs without a limit |

These have no substitute, and a missing one fails the gate: `nim`, `nph`, a C
compiler, `java`, `jq`, `tla2tools.jar`, Alloy 6.2.0 and an admitted Z3. A
system without Java can still run `nimble test`.

The vendored C SDK's own tests run first. At revision `331c4aa5a` its library
compiles on Linux, Darwin, FreeBSD, OpenBSD and NetBSD. It has no peer credential
adapter for DragonFly or Redox, so there the gate stops before any Hagia test.

The gate builds every SDK test program and runs those that build. It names the
rest, counted against the SDK's Linux list, because the SDK itself drops some
programs on other systems. The names must equal the list for that system in the
table below. A program that newly fails to compile stops the gate, and so does a
listed one that is now built. `sophia_9p_client_test`, `launch_auth_test`,
`wm_files_test` and `wm_session_test` cover the SDK code Hagia uses and are
required everywhere. Vendored files change only by vendoring a published SDK
revision.

One test may be skipped: "SIGTERM reaches Hagia as a PID namespace init", in
`tests/tgraceful_stop.nim`, where `/usr/bin/unshare` or `/proc` is missing. It
prints its reason. `tools/check_sophia_policy.sh` holds the one table of what
each system may miss. It prints `hagia_sdk_tests`, one `hagia_sdk_left_out` line
with the reason for each program left out, and `hagia_policy_skips`, and fails on
any difference:

| System | Expected skips | SDK tests left out |
| --- | --- | --- |
| Linux | 0 | none |
| Darwin, FreeBSD, OpenBSD, NetBSD | 1 | the nine image, handoff, descriptor and control ring fixtures that need Linux; the script names each |
| DragonFly, Redox | 1 | none listed; the library does not compile yet |
| Any other | refused until it is added | |

What was run where, as of 2026-12-26:

| System | Evidence |
| --- | --- |
| Linux | The full gate. The substitutes were run with the first choices hidden. |
| macOS, arm64 | By the Mini, natively, with SDK `331c4aa5a`: `nimble test` passes, 542 pass, one skip and nine SDK tests left out, all expected. The format check and the models passed separately. No session. |
| PureDarwin | By the Mini: the same 41 tests at the older pin `2ba92d984`. |
| FreeBSD 15.2, amd64 | The policy gate, `tools/check_sophia_policy.sh`, passes in a VM with SDK `331c4aa5a`: 542 pass, one skip and nine SDK tests left out, all expected. Hagia's programs were cross-built on Linux with Zig 0.16.0; the SDK's C tests were built there. `nimble verify` has not run there: no Nim build, format check or models. No session either. |
| NetBSD | Nothing run. The binary, its tests and the SDK's tests compile and link from Linux against Zig 0.16.0's headers. |
| OpenBSD | Nothing run. The same programs compile and link from Linux, with the `nim.cfg` line below. |
| DragonFly | Nothing run. `nim check --os:dragonfly` accepts the source, which checks no header. |
| Redox | Nothing run, and nothing can be built: Nim 2.4.4 has no such target. |

Code should ask whether a feature exists, not which system it is on. These
places still name a system:

- `src/sophia/policy_signals.nim` uses `pipe` and `fcntl` where `macosx` is
  defined and `pipe2` elsewhere. `pipe2` comes from Nim's `posix/linux` module.
  It compiles for FreeBSD, OpenBSD and NetBSD; DragonFly and Redox have the call
  too, untested. `declared(pipe2)` cannot replace the name: that module declares
  the call for every target, macOS included.
- `nim.cfg` includes `string.h` in every C file on `openbsd` only. The dependency
  `nimcrypto` takes `explicit_bzero` from `strings.h`, where OpenBSD does not
  declare it.
- The table of expected skips and SDK tests above, on purpose.

Log times are wrong on the BSDs. The `chronicles` library asks for clock 5, which
is the coarse wall clock on Linux only. On FreeBSD and OpenBSD clock 5 is the
uptime, so a line there is dated a little after the start of 1970. NetBSD has no
clock 5, and the library does not check for the error, so the time printed is
undefined. Version 0.12.2 and its current source both do this; it is reported
upstream as `status-im/nim-chronicles` issue 201. Only the log
lines are affected: the evidence file takes its time from Nim's own wall clock,
and deadlines use the monotonic clock.

For Redox, from source only. Hagia needs `poll`, Unix stream sockets, `fcntl`,
`sigaction` with a self-pipe, `fsync` on files and directories, `lstat` and a
monotonic clock. The Rust `libc` crate 0.2.192 declares all of these for Redox,
which does not show that they work. Hagia never passes a descriptor over a
socket: the launch-authentication descriptor is inherited by number. The first
thing missing is a Nim target.

These still need Linux. `nimble verify` runs none of them:

- `tools/live_reload.sh` checks the running process through `/proc`.
- `tools/check_sdk_export.sh` uses GNU `timeout`, `realpath -m` and `sha256sum`,
  and needs a Sophia checkout.
- `tools/sophia_pairing` reads `/proc` and isolates its runs with `bwrap`.

## Private WM test build

The disposable guest uses `-d:sophiaPrivateWm`. In this build the WM
session takes no arguments or socket path. Session passes a connected
9P stream as `PROBE_ROLE_FD` and the launch relay as
`SOPHIA_LAUNCH_AUTH_FD`. They must be distinct descriptors above standard
I/O. The SDK still authenticates the connection through the relay.
An ordinary build ignores `PROBE_ROLE_FD` and requires the named endpoint.

The paired experiment adds `-d:sophiaPolicy9p`. This binary accepts no
arguments or policy environment names, including legacy or empty values.
It reads the single `policy` fragment on the authenticated root under the
bootstrap deadline and the one MiB profile limit. It closes that fid before
the WM SDK takes over. Parsing, capability requirements and activation use
the same rules as the staged candidate. A missing or invalid fragment ends
startup. There is no local profile fallback.

With just those two flags Hagia recomputes the scroll position when it
restarts. Session retains the scene. To recover the policy model too,
add `-d:sophiaCheckpoint9p` and `-d:sophiaCheckpointSdk=/absolute/path/to/sdk`.
This opt-in build uses an external C SDK test checkout at
`c31a9a00a694d00931cedbebb89ea5d5c170d129`. All other builds keep the
signed vendored SDK.

The protected test client reads the pinned `checkpoint` before handing the
authenticated connection to the WM dispatcher. An empty file means a fresh
start. On replacement Hagia reconciles the restored model against the scene
and requests a refresh. Only committed projections trigger a save. The
dispatcher borrows the encoded model for at most one save at a time, with
a four-second deadline. A failed transfer ends the connection. There is
no retry on an uncertain write.

Neither 9P test build supports SIGHUP reload. State survives a WM restart
within the same Session only. Ordinary builds and the private file test
retain their existing behavior.
