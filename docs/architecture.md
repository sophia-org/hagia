# Hagia Architecture

Hagia is the standalone Sophia-native successor to Triad's spatial-policy
ideas. It is not a compositor, a River compatibility layer, or a privileged
Sophia component.

## Ownership

Sophia Engine owns physical input, output state, scene validation, atomic
commit, rendering, and scanout. The Sophia session owns process supervision,
application launch, logout, and endpoint admission. Hagia owns only its private
spatial-policy model and bounded proposals.

Hagia never receives client titles, classes, application IDs, PIDs, paths,
namespaces, XIDs, pixels, renderer handles, raw input, or portal payloads. The
policy model stores stable Hagia IDs; opaque Sophia surface and output IDs stay
inside `src/sophia`.

Overview arrangement, navigation and selection belong to WM policy. Sophia's
generic presentation support displays retained application content
at independent destination rectangles while preserving normal client geometry.
The WM proposes spatial intent and receives reduced authorized actions; it does
not acquire rendering or raw input authority. The
[overview plan](notes/plans/64ac6jf6-workspace-overview-across-hagia-narthex-and-sophia.md)
records the ownership correction and the paired rendering-foundation contract
work and integrated headless acceptance.

Scrolling overview previews use a private strip: normal columns retain their
sizes, maximized windows occupy the work area, and fullscreen windows occupy the
physical output size. Expanded tiles in a shared column get virtual columns;
selection and confirmation still name the original windows. The strip is scaled
at a fixed 50%, clipped to its output and workspace row, and never committed as
ordinary client geometry. Floating families resolve after their preview parents.

The overview and its keyboard navigation use the same rows per monitor.
One trailing row offers an empty destination. A workspace with a minimized
or stashed window remains occupied. If no existing view is free, a null
view in the transient selection requests a new workspace on confirmation.
The normal workspace limits apply. Until confirmation, the row has only
a presentation target and consumes no tag, view or checkpoint identity.

The detailed allocation of retained Triad features is recorded in
[`capability-map.md`](capability-map.md). That ledger also records the River and
Niri lessons used by the port without treating either Wayland compositor as a
Sophia dependency or authority model.

Port completion is defined by the
[`triad-port-ledger.md`](triad-port-ledger.md). The initial fixed profile is an
experimental boundary proof, not the revision-3 feature ceiling. Retained
Triad behavior may expose missing WM facts or operations while it is ported, so
`sophia_wm_v1` must remain revisable until that ledger closes.

The engineering form of this port is normative in the
[style guide](style-guide.md), [data-oriented design](data-oriented-design.md),
and [DRY principles](dry-principles.md).

## Layers

- `src/types` contains every passive record: logical IDs, policy records, the
  action vocabulary, reducer messages, wire layouts, and bounds. It holds no
  logic and imports no logic module.
- `src/state` owns ID generation, queries, pure value arithmetic, and the model
  lifecycle. `src/entities` owns every index mutation. `src/systems` owns
  behavior and reaches state only through those two.
- `src/policy/reducer.nim` maps typed messages to pure candidate updates and intents.
- `src/policy/projection.nim` computes output projections without mutation.
- `src/runtime/reducer.nim` owns connection, candidate, settlement, and effect state.
- `src/runtime/effect_executor.nim` executes injected outer I/O and returns typed
  completion messages.
- `src/config` discovers, expands, partitions, stages, and migrates desktop profiles.
- `src/config/policy_endpoint.nim` resolves the explicit WM socket selection
  without connecting. Dual transport selection refuses; failures never select
  another wire.
- `src/config/policy_environment.nim` reads Sophia's WM policy environment:
  `SOPHIA_WM_POLICY_*` by presence, legacy `HAGIA_POLICY_*` only when unset.
- `src/observability.nim` separates redacted Chronicles operations from the
  opt-in, schema-versioned evidence stream.
- `vendor/sophia-desktop-sdk` pins the standalone C SDK's source, inventory and
  signed commit object. Its public WM file/session API owns 9P framing, typed
  records, bounded intake, candidate custody, acknowledgements and snapshot pins.
- `src/sophia/desktop_sdk.nim` is the FFI and explicit C source build boundary.
  `sdk_rows`, `sdk_snapshot`, `sdk_cycle` and `sdk_candidate` convert public SDK
  values to and from Hagia's passive records. Borrowed snapshot rows are copied
  before their pin is released; candidate backing storage outlives submission.
- `policy_snapshot.nim` and `policy_projection_validation.nim` own complete
  policy-value checks. No legacy identity exception remains in production.
- `tests/support/wire` holds independent Nim byte encoders and decoders for
  conformance comparisons; production modules do not import them.
- Shell surface policy is not in this repository. It belongs to Narthex, a
  separate client that receives sanitized descriptors and never learns surface
  identifiers, coordinates, or icons.
- `src/sophia/policy_adapter.nim` reconciles complete Sophia snapshots and
  lowers logical projections back to current opaque identities.
- `src/sophia/policy_session.nim` stages private candidates and promotes only
  projections that Sophia explicitly commits.
- `src/sophia/policy_checkpoint.nim` validates and atomically replaces the
  optional private session checkpoint.
- `src/sophia/policy_loop.nim` runs profile activation and settled cycles through
  `PolicyWire`, the typed injectable boundary also used by pure policy tests.
- `src/sophia/wm_file_wire.nim` adapts the SDK session to `PolicyWire`, owns its
  storage and borrowed socket lifetime, drains receipts and closes on failure.
  It does not allocate fids, encode 9P requests or implement retry custody.
  With Session's launch descriptor, the same owner polls the SDK authentication
  helper and retains its role client for the WM session's borrowed-root lifetime.
  The SDK marks the relay close-on-exec; the owner closes it on teardown.
- `src/sophia/wm_file_client.nim` validates candidate settings, connects the
  explicitly selected file endpoint and runs the policy loop.

The adapter exposes a snapshot to policy only after the immutable file object
validates. The SDK file reader
pins the opened object to its Cycle identity; file fragments do not enter the
policy model. A projection completely replaces every affected output.
Rejected or interrupted work is discarded before it can mutate Hagia's last
committed model or the Engine-owned scene.

Trusted launch placement is the one negotiated snapshot extension to that
frozen scene. Ordinary begin/end counts still describe only ordinary chunks;
the `0xFF00` extension appends afterward with dense ordinals. It carries only a
generational surface handle and an opaque nonzero class. Hagia applies supported
classes to the first admission only, and Sophia consumes the grant only after
that manage projection commits, so stale cycles and reconnect do not lose it.

## Triad Port Boundary

The port starts with Triad's useful architecture: typed logical identities,
tag-first membership, stable views, explicit state transitions, and pure layout
projection. It does not start by copying Triad's runtime tree. River handles,
Wayland protocols, shell surfaces, output management, process launching,
metadata rules, screenshots, input configuration, and compositor-shaped state
remain outside Hagia policy.

Tags and views are private Hagia data. Each window has a nonempty `TagId` set and
one home output. The checked-in profile defines nine shared tag slots; every
output owns nine distinct stable views that select those slots. Sharing the
bounded slots preserves conventional cross-output view semantics and supports
all sixteen protocol outputs without conflating identity with a tag mask. A window
is eligible when its home output matches and its tags intersect the active
view. Sophia sees only the resulting ordered output projection.

Tiling derives a work area from the output's panel-adjusted bounds and explicit
struts. Uniform `gaps` reserves cross-axis padding in geometry and along-axis
padding through the scroller camera, with no second horizontal inset. Legacy
outer/inner profiles retain their former insets. Checkpoint version 16 stores
the selected gap model, one uniform gap, and four struts; versions 4 through 15
migrate to legacy settings. Gap actions change ordinary spacing only. Edge
maximization and fullscreen bypass struts, retaining their original bounds.

The resize keys act on what the layout shows. In tile, right-tile and
center-tile, and in mixed while it is a tile, width moves the master ratio and
height moves the focused window's share of its master or stack group; a positive
step always grows the focused window. A deck has the width half only. Fullscreen
and maximized windows, grids, monocle, spiral and the tree layouts ignore both
keys, and only a scroller changes column widths and scroller heights. The keys
that maximize, cycle or expand a column do nothing outside a scroller. Each window
keeps its share as a relative tile weight. Checkpoint version 20 stores it; older
checkpoints restore equal shares.

Each view keeps its own master count and master ratio. The master keys and the
width key change only the view the output shows. The profile's `master-count` and
`master-ratio` are what a new view starts with, and applying a profile, at
startup or on reload, gives them again to every view that holds no window. A view
with windows keeps what it has. Checkpoint version 21 stores both; older
checkpoints give every view the one global pair they had.

Columns are stable logical entities. Each view retains its native layout
selection independently of dense storage order. Widths use bounded Q16.16
scales and 64-bit intermediate arithmetic. All layout families emit final
integer target geometry. Hagia does not animate, render, or retain client
pixels.

Placements are ordered bottom to top. In scrolling layouts, edge maximization
retains a private preference while deriving expansion from the output's focused
tiled window or dialog family. While a tiled pane has effective edge expansion,
ordinary background tiled placements and their dialogs leave the presented
layout. Their canonical windows, columns, widths, and camera intent remain.
Fullscreen placements retain their separate rule; independent floating overlays
remain available. Moving focus to another column restores the strip placements
and the background pane's ordinary geometry and camera translation membership;
returning focus restores expansion to the work-area edges. Leaving edge mode
therefore admits newly presented neighbors at their current layout positions,
without replaying motion from behind the expanded pane into the new gaps. An independent
floating overlay preserves the last tiled focus's expansion. Column maximization
instead uses full column width with configured gaps, suppressing edge expansion
without replacing the saved proportional width. Selecting edge maximization
from column maximization clears the column mode. Fullscreen remains a separate
presentation at physical output bounds.

Effective edge-maximized placements and the focused full-width column's pane
sit above ordinary placements; fullscreen sits above both. Column elevation
follows the same focused family as edge expansion, so F-to-M retains protection
while neighboring columns animate toward their new positions. It changes only
stacking: column geometry keeps its gaps, ordinary presentation bit, and camera
membership. Moving focus to another tiled family releases column elevation.
Dialogs stay above their parents. Ordinary layout order is preserved when
neither edge nor column presentation is active. Sophia validates and presents this
order without choosing Hagia's stacking policy.

The adapter retains the last emitted maximize bit per live generational surface,
committing it with the candidate. A matching scene echo preserves private edge
intent; a changed external maximize bit updates it. This prevents an inactive
pane's ordinary presentation from erasing its retained edge preference. Private
checkpoint version 15 introduced that echo state. Older checkpoints infer it from
observed presentation and resolve combined column/window maximization in favor
of the edge presentation the previous implementation displayed.

### The scroller

The scroller follows niri, and the parts worth stating are the ones that are
easy to get subtly wrong.

A column's width is a proportion of the room a column can occupy, which is the
viewport less the gap it carries: `(usable - gap) * proportion - gap`. It never
depends on how many columns there are. That is the difference between a
scroller and a tiler, and it is what lets the strip grow past the edge instead
of making every column thinner. A column that never chose a width shows the
configured default; a proportion is bounded at both ends, because a width is a
preference and an unbounded one puts every other column out of reach.

A window's minimum size beats the proportion. A proportion is a preference and
a minimum is a fact, so the resolved width is clamped to the constraints the
column's windows carry.

Full width is a flag the column holds, not a width it was given. Writing the
width over would lose what the column had, leaving the operator no way back
once focus moved; anything that sets a width clears the flag.

The camera retains an offset and the last committed focused column's strip
position independently for each axis. Projection preserves that anchor when
columns before it are inserted or removed. On-overflow reveal uses the actual
incoming column, centers when the incoming adjacent pair cannot fit, and
otherwise moves only enough to reveal focus. Single-column centering applies
only when one column is visible. Repeating an unchanged projection is stable.

When the active output changes views, it keeps focus if the window
still belongs to the new view. Otherwise it restores the most recently
focused eligible window before projecting the layout. That keeps the
focus and the saved scroll position together when the operator returns
from an empty view.

New tiled columns are inserted after focus. Closing a freshly opened focused
column restores its opening focus and camera until navigation clears that
context. Ordinary close chooses a surviving member or adjacent column;
reconciliation preserves this fallback when the removal snapshot has no focus.
Directional navigation stops at outer edges, permits adjacent-monitor handoff
when `arrow-crosses-outputs` is enabled (the default),
and remembers each destination column's last focused member. Empty monitors
remain traversable in either direction; entering one must not prevent returning
with the opposite arrow when crossing is enabled. Checkpoint version 19 persists
this preference; older checkpoints migrate with crossing enabled. Explicit
output switching is independent of the preference. Handoff preserves each monitor's selected workspace
and remembered focus. Explicit cycling remains a separate wrapping action.

Checkpoint version 14 carries camera anchors, opening context, the
focus-follows-mouse setting, and whether each floating position is a rule or a
decision; versions 4 through 11 migrate with empty anchors, version 12 migrates
with the setting off, and version 13 migrates with every stored floating
position treated as the operator's, because it cannot say which were not.

### Launch origin

An application launched from another one opens where the launcher lives, even
when the operator has moved on before the window appears. Hagia publishes an
opaque token for every live managed top-level, hidden ones included, standing
for the place that window occupies rather than for the window itself; windows
sharing a place share a token, which bounds the cache by places. Sophia freezes
one when a child connects, resolving process ancestry itself, and echoes it
back when the child's first surface is admitted. Hagia never learns a PID, a
title, or what launched what — only that a surface carries a token it minted.

Optional capability bit 14, negotiated whenever both sides support it; there is
no profile setting, because a token that is never echoed costs nothing.
`ProjectionLaunchContext` (kind `0xff05`) travels outbound and
`SnapshotLaunchOrigin` (kind `0xff06`) inbound, as uncounted extension records
of twenty-four bytes, at most 1024 each, gated in both directions. A record is
refused unless its epoch is this connection's, its generation and token are
nonzero, and no surface appears twice; index zero is a valid surface and the
all-ones index is not.

Placement order on a first admission is restored state, then a transient owner,
then an explicit class, then origin, then ordinary. A launch places on the
logical output and tags the token names and does nothing else: the active
output, the active view, and focus all stay where they are. An unknown or
evicted token, an output no live handle maps to, or tags a pruned workspace has
taken with it all resolve to nothing and the window opens where it otherwise
would have. Tokens are session-local and never checkpointed — a new connection
clears the space, so a token from a previous one cannot point a launch at a
place the operator has since rearranged.

### Dialogs

A dialog's position is a rule rather than a rectangle. It sits centred on the
window it belongs to, evaluated inside the projection that placed that window,
so a parent that scrolled, maximised, or went fullscreen carries its dialog in
the same cycle with nothing stored between cycles and nothing arriving a frame
late. The size is the client's; only the position follows. Centring is clamped
to the output, so a parent scrolled most of the way off screen leaves its
dialog at the edge rather than following it out of reach.

Moving or resizing a dialog spends the rule: the position becomes the
operator's and nothing recomputes it, including a later parent move. That
distinction is stored, because the two cases produce rectangles that look
identical and guessing from the rectangle is how a dragged dialog springs back.

A dialog shows while the window it belongs to does. A minimized parent, a
parent whose view is not active, or one that has left the output takes its
dialogs with it. Focus does not: a dialog left open while the operator works in
an unrelated window on the same screen stays where they left it.

Dialogs stack directly above the window they belong to, whatever layer that
window is in, and family order outranks the focus raise -- raising a parent
must not put it over its own dialog. Siblings stack by how recently each was
focused. Closing a focused dialog hands focus to the most recently used dialog
still open on the same parent, then to the nearest ancestor still eligible, and
only then to the ordinary column fallback; nothing in the background is
selected. Utilities keep independent placement, and popup surfaces stay outside
WM policy entirely. As with all policy state, a candidate
is promoted only after Engine commit. Hagia does not run animation clocks:
optional `translation_groups` capability bit 12 submits one opaque group per
scrolling view and final translation alongside ordinary placements. Sophia
owns the GPU spring, frame scheduling and presented input geometry. Without
the capability, final placements still work immediately.

The vertical scroller is the same machine seen from ninety degrees away: it
turns the output on its side and runs the horizontal code, then turns the
result back. A column's width is therefore just the extent along whichever
axis the view scrolls, and `default-row-height` and `preset-row-heights` name
that extent in vertical mode. Both inherit the column values when unset, so a
profile that never mentions rows behaves as it always has. Anything that
reasons about the strip -- the projection that draws it, an action asking what
is on screen -- goes through the same transpose, because two views of the same
strip would eventually disagree about where a column starts.

`tests/tscroller_ops.nim` applies operation sequences and checks those
invariants after each one, which is how niri tests the same layout.

## Scroller Vocabulary

The scroller takes niri's configuration vocabulary, because it already
computes the same geometry and two names for one measurement would only
invite them to drift. Everything niri does not model keeps the Triad names it
was ported under. The seam is worth stating outright, since the two
vocabularies sit in the same `policy` block:

| | Keys |
| --- | --- |
| niri vocabulary, niri semantics | `gaps`, `struts`, `default-column-width`, `preset-column-widths`, `center-focused-column`, `always-center-single-column`, the `{ proportion N }` / `{ fixed N }` value grammar, and the `(working - gaps) * p - gaps` width formula |
| niri vocabulary, divergent default | `center-focused-column` defaults to `on-overflow` where niri has `never`; `always-center-single-column` defaults on where niri has it off. Stating either key reproduces niri exactly, so the divergence only reaches a profile that states neither |
| niri has it, Hagia does not | `preset-window-heights`, `default-column-display`, `empty-workspace-above-first` |
| niri has it, deliberately not ported | `default-column-width { }`, meaning "size the surface at zero and let the client choose". See below |
| Triad vocabulary, no niri counterpart | the tile, grid, monocle, deck, spiral and tree layouts, views and tags, scratchpads, `master-count`, `master-ratio`, `gap-step`, `default-row-height`, `preset-row-heights`, and the vertical scroller itself |

`default-row-height` and `preset-row-heights` are on the Triad side of that
seam, and are not niri's `preset-window-heights` under another name. niri's
key sizes a window *inside* a column -- the cross axis -- which Hagia spells
`WindowData.heightScale` and does not expose as a preset list. These two name
the scroll-axis extent of a layout niri does not have.

niri's empty `default-column-width { }` is refused rather than accepted and
reinterpreted. It means "configure the surface at width zero, let the client
pick, then learn the size from what it commits", and `projectLayout` is a
pure function of the model that has to produce a concrete width: every column
to the right of this one is positioned from it. Honouring it would make strip
geometry a function of the last committed frame, which is the settlement
direction inverted. A client resizing itself would move every column beside
it.

## Recovery Direction

A complete Sophia snapshot is the restart boundary. Hagia reconciles it into a
candidate cloned from the last committed private model. A committed outcome
promotes that candidate; stale, invalid, timed-out, disconnected, malformed, or
interrupted attempts discard it. Connection loss terminates the client so the
Sophia supervisor owns restart and a fresh connection epoch. `SIGTERM` and
`SIGINT` end it the same way at the next wait, after closing the session: a
candidate in flight is discarded, never replayed, and the checkpoint keeps the
last committed cycle.

The live recovery harness may arm one named, marker-bounded crash hook after
negotiation, complete snapshot assembly, projection phases, checkpoint writes,
or session-operation boundaries. These hooks are inert without the explicit
proof environment and never alter normal settlement semantics.

Loss of an output migrates its views, columns, and windows to a surviving one.
Nothing remembers where they were, and an output that comes back is a new, empty
one. Reused opaque IDs with a new generation
receive new logical identities. An optional session-local checkpoint retains
the private adapter/model candidate across a new Hagia process. It is
size-bounded, written owner-only through a same-directory fsynced atomic
replacement, and validated before complete snapshot reconciliation. It is not
a portable configuration format. Sophia allocates the path inside its private
policy endpoint directory, so the file survives supervised child replacement
but is deleted when the owning session ends. A checkpoint write failure disables
further writes for that client epoch and reports a diagnostic; it does not turn
an optional recovery optimization into a policy-session failure.

After a restored checkpoint reconciles and its first projection commits, Hagia
advances its private generation and emits exactly one `PolicyDirty` request for
the complete live output set. The request contains no placement or private
identity. Sophia answers with an ordinary fresh snapshot/request cycle; normal
action cycles do not create redundant refreshes.

The revision-3 black-box proof keeps one authenticated connection and private
adapter across eleven Sophia-owned cycles: constrained single output,
two-output partition, output loss with migration, the same raw output returning
at a new generation, an ordered focus action, timeout discard, and successful
post-timeout recovery. Committed proposals must pass Sophia's canonical
reducer. Stale-scene and deliberately invalid candidates are also rejected and
discarded before later successful cycles. This is offline lifecycle evidence;
it does not claim live KMS hotplug or installed-session promotion.

## Management Lifecycle

Engine starts a policy cycle from a complete snapshot and one reduced cause.
Hagia stages the cause against a clone of its last committed model, returns a
complete projection for every affected output, and promotes the candidate only
after Engine reports a committed outcome. Non-idempotent actions remain
ordered; only replaceable scene refreshes and continuous interaction geometry
may coalesce.

Hagia may request a fresh cycle after a private configuration or policy change.
The request carries no geometry and grants no scene authority. Engine responds
with a new complete snapshot, validates the ordinary projection, and preserves
the last coherent scene while client sizes or presentation state settle.

Animation remains Engine state derived from committed and target geometry.
Hagia stores stable logical policy and emits integer targets; it neither drives
a frame clock nor retains animation snapshots.

Engine reduces a captured pointer move or resize to ordered
Begin/Update/End/Cancel interactions carrying an exact target and bounded
output-local geometry. Replaceable updates coalesce to the latest value; a
terminal phase is never replaced. Hagia validates the target against the
complete snapshot, checks its movement or resize capability and output bounds,
and stores only committed floating geometry. It receives no raw motion stream,
button, device, or global pointer history. The wire retains Drag and Scroll
values, but the freeze profile emits only Move and Resize.

## Desktop Profile

The user-facing profile is `${XDG_CONFIG_HOME:-$HOME/.config}/hagia/config.kdl`.
Discovery prefers an explicit absolute path, the XDG file,
`/etc/hagia/config.kdl`, then compiled defaults. Top-level includes are
depth-first and bounded to depth 10, 64 owner-safe regular files, and one MiB
in aggregate. Cycles, duplicate settings, unknown ownership, and hard-control
overrides fail closed.

`examples/config/default.kdl` owns the generic project default and is embedded
at compile time. It contains no host topology, local application path, or
personal shortcut policy. A user profile may replace it through normal
discovery without becoming product source.

Expansion produces one SHA-256-identified `DesktopProfileGeneration` and seven
provenance-bearing authority candidates. Hagia consumes only the policy
candidate. Hagia prepares that candidate on a clone, reconciles configured
view count and admitted native layouts against stable live identities, validates
all relationships, and promotes only the complete candidate; preparation
failure leaves the prior model byte-for-byte checkpoint-equivalent. The trusted
Sophia session coordinator validates the complete
profile, stages exact owner-only fragments with the same generation and digest,
and passes Hagia only the immutable policy-fragment path. The executable
coordinator reducer requires
all seven authorities to prepare and activate that identity before promotion;
any failure emits generation-wide idempotent rollback while preserving the
last-known-good profile. Every attempted generation advances a monotonic
counter even when rejected, so an old generation never re-enters admission and
delayed completions cannot alias a retry; counter exhaustion is terminal.
The generation/digest lifecycle, partial barriers, rollback, and stale
completions are exhaustively model checked by the repository's TLA+ gate.
Sophia now ports the same pure transition shape over its canonical authority,
generation, and digest types, with mirrored tests for the rejected-generation
reuse defect found during Hagia's formal-verification pass. Its startup-only
driver now completes both barriers or cancels the failing phase and attempts
generation-wide rollback, including every participant after a rollback
failure. Sophia also has one shared pure authority-participant transition model
instead of seven bespoke implementations. It consumes generations
monotonically, retains the last admitted full key, makes exact retries
idempotent, restores the exact previous active key, treats only strictly older
cleanup as stale, and rejects a same-generation digest mismatch. Because the
startup driver stops preparation after the first rejection but rolls all seven
authorities back, a skipped participant consumes the exact unseen rollback key
as a no-state tombstone. A test-only refinement executor drives the real
coordinator effects through seven independent participants and proves
convergence or exact single-authority recovery divergence at every failure
position. No production handler invokes that model yet. Startup may eventually
hide partial local activation behind the graphical launch gate. Requested
reload does not need that assumption: it restages the fragments and replaces
the policy client, so the new profile is read by a process that starts fresh
against it. Watching the file for changes remains disabled until a separate
global visibility and recovery protocol is proved and populated through
dedicated authorities.

Sophia's startup configuration now retains one canonical immutable typed
candidate bundle after verifying every raw authority candidate against the
profile's exact generation and digest. Input, output, session, and shortcut
consumers use that bundle; public policy setup no longer reparses the shortcut
section. Policy, shell, and broker payloads remain in the provenance-bearing
profile for their owning handlers. This narrows candidate ownership and removes
duplicate parsing without treating admission data as activated authority state.
A prepared-profile aggregate now returns the raw provenance-bearing generation,
its exact activation key, and the derived typed bundle from one load/prepare
pass. The validated raw-profile API delegates to that path and discards only the
derived bundle when a caller explicitly requests the raw view.

Sophia now has an authority-local staged-fragment admission function matching
this repository's independent policy-reader constraints. It reuses Sophia's
bounded owner-safe file checks, rejects symlinks and cross-authority sections,
requires the exact coordinator generation/digest, validates settings and
duplicates, and reconstructs the existing provenance-bearing raw candidate
DTO. Round-trip tests cover fragments for all seven authorities. The Nim reader
remains independent conformance evidence rather than a shared runtime
dependency.

Sophia now also centralizes one authority's participant identity and payload
ownership in a generic pure candidate slot. The slot holds only bounded active,
previous-active, and prepared payloads; it accepts either the canonical typed
candidate or an admitted raw fragment, delegates identity transitions to the
shared participant reducer, and mutates payload state only after that
transition succeeds. Exact retries compare semantic settings while ignoring
staging-path provenance, but authority, key, or payload conflicts fail without
changing either state. Exact rollback restores the previous payload. This is an
authority-local building block, not a coordinator-owned copy of all authority
state, and no production effect handler invokes it yet.

Sophia's offline coordinator refinement executor now uses seven of those slots
instead of identity-only participants. The existing failure-position matrix
therefore proves candidate payload promotion, complete last-known-good payload
restoration, exact rollback divergence, and deterministic recovery alongside
the coordinator and participant identities. A second integration case stages
the compiled profile, re-admits all seven owner-safe fragments through Sophia's
shared loader, and proves every semantic payload is promoted under the exact
shared key. This strengthens startup evidence without creating a production
slot collection or effect path.

Sophia's first production-owned preparation seam is now session-local and
pure. Explicit CLI application additions, arguments, startup order, and action
selectors are parsed once into a bounded immutable overlay. The session
authority applies that overlay and the canonical typed session candidate to a
clone of its trusted application registry, preserving CLI precedence and
discarding the clone on unknown, ambiguous, duplicate, or over-limit values.
This does not activate the participant or enable desktop-profile reload.
Trusted startup now retains the canonical typed session payload in a real
session-owned generic slot and derives the effective application configuration
from that slot's candidate. Tests require exact bundle/key parity and
`Prepared` phase; configuration assembly cannot promote the slot.
The generic slot now has one shared prepared-candidate constructor, avoiding
repeated initialization sequencing. Sophia's public shortcut owner uses it to
retain its own typed candidate and resolves registrations only from the slot
payload. Session and shortcut state remain with separate owners rather than a
coordinator-owned slot collection, and neither slot is promoted yet.
The startup typed bundle is now transient and partitioned exactly once. Session,
input, and output enter cohesive owner records backed by their separate
prepared slots; shortcut remains only as the transfer payload until its public
owner constructs the fourth slot. Keyboard/pointer overlay and output
reconciliation consume their owner payloads, leaving no long-lived centralized
bundle and changing no hardware state.

Public Hagia filesystem preparation now has one linear launch context created
immediately after trusted configuration parsing, before display sockets, seats,
input/output setup, or process launch. Sophia creates the owner-only policy
directory, stages the profile, re-admits all seven fragments against the exact
key, and retains named raw policy/shell/broker owners plus the prepared
shortcut owner. The typed session/input/output slots remain with their existing
owners. Public policy launch consumes the context once; early failure/drop
removes it before graphical startup. This is still preparation rather than
activation.

Sophia's synchronous coordinator now exposes prepare as a separate typed
startup barrier. It drains all seven prepare effects, performs generation-wide
rollback on any rejection, and otherwise stops exactly at `Prepared` with the
prior active identity unchanged and no activation calls. The full driver reuses
that same operation before activation, preventing orchestration drift.
Public Hagia startup now connects that barrier to the seven separate owners
through a transient fixed-field dispatcher. It runs before display, device, or
process setup; success retains the coordinator and every participant at the
same `Prepared` key, while failure at any position rolls all seven owners back
and aborts. An explicit Sophia startup option continues through the six local
owners, launches Hagia on the private policy endpoint, and admits the external
policy owner only after its exact prepare and activate acknowledgements. The
final policy completion promotes the shared key before display, seat, KMS, or
input setup. Rejection, disconnect, process failure, or a bounded admission
timeout terminates Hagia, rolls every owner back, and removes the private
staging directory.

Wire revision 3 reserves fixed-size profile prepare, activate, and rollback
commands and their typed completions for the external Hagia policy authority.
The SDK decoder rejects null identity components, malformed
digests, unknown outcomes, and nonzero reserved fields and is checked against
Sophia's generated golden corpus. Sophia requests the capability only for the
explicit pre-graphics activation path; normal policy startup remains unchanged.
Hagia's independent pure participant reducer now binds the loaded policy
candidate to that identity, accepts only exact phase transitions, makes exact
retries idempotent, and discards prepared or active candidate state on
rollback.
The policy client now contains a bounded startup-only socket loop that requests
the capability explicitly, reduces commands through that participant, and
sends the matching typed completion before accepting another phase. Its
socketpair test proves negotiation and exact prepare/activate ordering. The
cross-repository gate also launches the real Hagia executable through Sophia's
supervisor and proves complete owner activation and cleanup without acquiring
graphical resources. A supervised restart reuses the activated generation and
digest under a fresh connection epoch. That is what a requested reload uses:
the fragments are rewritten in place under a newer generation and the client
is replaced, so the restart path applies the new profile without a second
handshake being invented for it. Watching the file remains deferred until the
same global visibility and rollback guarantees exist beyond startup.

At startup, Sophia prepares the session fragment into bounded terminal,
browser, startup, and logout selectors and resolves them only against its
trusted application registry. Explicit CLI/session mappings remain superior.
For a normal native-policy session, any shortcut that names an unavailable
session capability rejects the profile before graphical startup; no executable
path or argument crosses into Hagia.

Sophia likewise prepares the input fragment into a typed startup candidate.
Keyboard RMLVO, repeat timing, and initial lock state overlay Sophia's effective
configuration with explicit CLI RMLVO values superior. Pointer configuration
lowers to a backend-owned libinput policy; unsupported requested settings fail
startup, and hot-plug configuration failure stops input acquisition instead of
silently degrading. Hagia receives no input candidate or device identity.
Device-scoped live activation and rollback remain part of the deferred shared
authority protocol.

The output fragment is also prepared into a typed, topology-independent
candidate before staging. It bounds exact connector identities, modes,
fixed-point scale, position, transform, enablement, a unique startup-focus
request, and VRR policy. This step performs no DRM/KMS operation; topology
reconciliation is a pure Sophia function over an immutable capability snapshot.
It preserves stable connector order and rejects unknown or disconnected
connectors, ambiguous/unavailable modes, unsupported scale/transform/VRR,
overlap, and all-dark results. Trusted snapshot construction, atomic KMS test,
activation, and rollback remain Sophia-owned and deferred.

Sophia's existing atomic scanout owner now provides the read-only side of that
trusted snapshot: Engine output identity, exact kernel connector identity,
bounded advertised and selected timings, and VRR property status. This reuses
the owned libdrm selection rather than creating a parallel discovery path.
A pure coordinator adapter joins those facts to Engine outputs by stable
identity and constructs the immutable configuration topology. It preserves
Engine semantic order, derives checked current positions, and rejects missing
or duplicate identities and selected-mode/pixel-size disagreement. It exposes
only the current backend's integer scale, normal transform, and completely
discovered VRR capability. Native startup now runs this projection and
reconciliation after creating the atomic owner but before launching graphical
clients. Failure aborts startup; success is recorded as reconciled but not
activated. Atomic testing, apply, and rollback remain deferred.

The semantic Triad migrator now lowers supported keyboard, XKB, mouse,
workspace-count/default-layout, terminal/logout, and named-output values into
those typed profile sections. Valueless flags become explicit booleans,
`mouse` becomes the global pointer candidate, `disabled` becomes canonical
enablement, and legacy adaptive-sync becomes typed VRR policy. Duplicate or
out-of-range values are reported as unsupported instead of inheriting Triad's
last-writer behavior. Physical output `layout` remains explicit in the report
but is not guessed: automatic scale and transform require the trusted topology
adapter before positions can be derived safely.
Sophia exposes the same complete typed preparation path through
`sophia config check --desktop-profile=/absolute/path`, allowing generated
profiles to fail before graphical startup without device discovery or
activation.

The shortcut fragment owns physical matching but not the invoked behavior.
Bindings therefore carry explicit `policy:` or `session:` targets. Both
independent profile implementations normalize chord identity, reject duplicate
or reserved emergency chords, cap the candidate at 256 bindings, and prohibit
pointer-to-session authority crossings before staging. The recorded Triad
baseline currently reduces to 41 safely representable startup bindings; all
137 source bindings remain present in the migration report. A separate
recorded daily-driver authority fixture proves the typed
input/output/session/workspace transformations.

## Observability

Chronicles emits redacted operational events at the level selected by
`HAGIA_LOG_LEVEL`. The separate `HAGIA_EVIDENCE_NDJSON` sink is disabled unless
an absolute path is supplied. Its schema contains only reducer, configuration,
settlement, checkpoint, and connection correlation fields; it excludes raw
Sophia handles and application metadata and rotates at bounded size.

## Output launch bookmarks

Alongside inherited window origins, the Sophia adapter can publish a committed
opaque token for every output's current workspace, including empty outputs.
Sophia captures this token when accepting a dock/menu launch and echoes it for
the authenticated application's first top-level. Hagia resolves the original
workspace without changing focus or revealing workspace internals to Session.
Output tokens remain stable for the WM connection epoch within the shared
1024-token bound; exhaustion makes new destinations unavailable. Rejected
candidate projections never publish their bookmarks, and checkpoints contain
none. Existing explicit placement and transient-parent rules retain precedence.
