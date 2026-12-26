---
id: yj0src8e
date: 2026-12-26
kind: plan
status: proposed
tags: [plan, milestone]
---
# Catch Hagia up with Triad since the July baseline

## Scope and exit

Hagia was ported from Triad `fb8fb27` (2026-07-22) and last compared with
it on 2026-09-04. Triad has 155 commits since, and every change of
behaviour dates from 2026-10-18 to 2026-12-20. On 2026-12-26 Triad
`origin/master` `f1a584a` was read against Hagia `377ef41`.

The comparison found five capabilities Hagia lacks and two small faults.
A second reading the same day, of each Triad diff and of the twelve pull
requests and five issues behind them, corrected h021 and h022 and added
h027 and h028. Both studies are kept outside the repository.
All of it is work in Hagia; none needs a change in Sophia. Each task
below is done when Hagia behaves as Triad does for it, with a test.

Not in scope, because each needs a Sophia change first: naming an output
by connector or by make and model, and workspace changes asked for by a
shell.

## h020

Triad chooses an output by direction: `focus-output`, `move-to-output`
and `move-workspace-to-output` take `left`, `right`, `up` and `down`.
Hagia steps through outputs in discovery order with its `-next` and
`-prev` actions, a choice `docs/roadmap.md` records. That order need not
match what the user sees once monitors are stacked or set in a grid.

Triad's rule is in `src/systems/outputs.nim` (`directionalOutput`). It
compares output centres. A candidate's centre must lie strictly on the
asked side. The nearest on that axis wins, a tie goes to the nearest on
the other axis, and then to storage order. Nothing on that side does
nothing; there is no wrap. Edges and overlap are not consulted.

Hagia already has each output's position and size from Sophia's
snapshot. It needs one geometric query, twelve actions (four directions
for each of the three commands), and reducer and migration arms.
Matching Triad exactly means keeping the full output rectangle beside
the work rectangle, which touches the checkpoint schema.

Sophia t429 has a three-output guest session that can check this.

## h021

Triad resizes tiled windows from the keyboard in master-stack layouts
and keeps a weight for each window (`b71dc57`, with `3873446` for live
restore). An outside user asked for it in Triad issue 20.

In Hagia the fault is live. `examples/config/default.kdl` binds
`resize-width` and `resize-height`, and in tile, right-tile,
center-tile, deck, grid and monocle the keys change nothing on screen.
They do change the scroller's stored widths meanwhile
(`src/systems/layout.nim`), so a later switch to a scroller shows sizes
the user never saw being set.

## h022

Corrected on 2026-12-26 after the Triad diffs were read. Hagia's
fullscreen is not bound to focus; only a scroller's edge-maximize is.
The faults are in stacking, and they are live:

- A focused window can be drawn under an unfocused fullscreen window
  (Triad `de72f0f`, `d7b345e`). Fullscreen always takes the physical
  rectangle and the top layer (`src/policy/projection.nim`), and nothing
  ends it when focus moves. Keys then go to a window the user cannot
  see. This reaches a tiled window in any layout and an independent
  floating window; dialogs are safe.
- In layouts that do not scroll, a maximized window that loses focus
  covers the focused tile. Same code; Triad has no counterpart.
- Floating a fullscreen or maximized window leaves it fullscreen
  (`src/systems/window_state.nim`; Triad `6b75bcd`).
- A maximized or full-width focused pane hides unfocused floating
  windows. Triad `e24f8e9` changed this. Hagia documents its rule as
  intended, so this one is a decision, not a fault.

These four and h023 change the same two procs, so decide the stacking
rule once. Not determined: whether Sophia's Engine alters the stacking
order Hagia sends, and whether a shown scratchpad is hidden by a
fullscreen window. Read this beside the open task on a maximized window
in a hidden view.

## h023

Triad has `switch-focus-between-floating-and-tiling`. Hagia has no
equivalent.

## h024

Triad's scrollers have a `fit-group` centering target (`a4ef244`, with
`67809f9`). Hagia has not.

## h025

Two small faults, found in passing:

- `examples/config/default.kdl` binds `Super+Left` to
  `focus-output-next` and `Super+Right` to `focus-output-prev`. The
  Shift pair below it has them the other way round.
- `docs/action-vocabulary.md` says 185 actions. The enum has 195.

## h026

Triad's configuration moved on in seven ways since the baseline. Sophia
matches keys and Hagia only names actions, so each belongs to one side
or the other.

| Triad change | Commits | Where the work lies |
| --- | --- | --- |
| Validation checks keys, modifiers, commands, arguments, modes and duplicate binds, and reports every error with file, line and column | `98b30c8` | Hagia for its policy file. Hagia already validates a candidate and keeps the last good one; it lacks the positions and the full list. Showing the errors on screen is shell or Session work |
| Multimedia keys can be bound and are bound by default | `a7c99a1`, `53851ec`, `53870a1` | Sophia first: no XF86 key name appears in `docs/configuration.md` or `sophia-config` (searched 2026-12-26, not tested). Then the default profile |
| Binds fire under every keyboard layout | `c726aed` | Not a fault in Sophia, which binds by evdev keycode. Sophia t431 asks whether position or symbol is intended |
| Key sequences such as `Super+o,w`, with a panel of the follow-up keys | `4604d5e` | Hagia: see h028. Sophia already accepts `bind "Super+w k"` with a `leader` and `sequence-ms` |
| The fallback config binds keyboard resize | `f3de399` | Hagia's default profile, with h021 |
| `bsp-preselect-cancel` is bound in the dwindle layout | `a833e4c` | Hagia's default profile, if the action exists |
| The hotkey overlay lists every key bound to a command and matches aliases | `0c2a16a`, `afc0071` | Shell work; Hagia supplies the names |

This task covers the Hagia rows: validation with positions, and a
default profile that binds what Triad's binds wherever Hagia has the
action. Compare `examples/config/default.kdl` with Triad's default
config bind by bind, and list each Triad bind as carried over, already
present, or waiting on a named action or on Sophia. The rows that wait
on Sophia need tasks in Sophia's queue.

When the default profiles are compared, note that Hagia binds `Super+m`
to `toggle-maximized`, the same as `Super+f`; Triad binds it to
`maximize-column`.

## h027

`hagia config check` accepts a bind to a `policy:` action that does not
exist. It checks only the characters of the target
(`src/config/profile.nim`, the `policy` arm). Sophia refuses the action
later; what the session then does was not traced. Triad's `98b30c8`
fixed the same class of fault. Check the action name against the
vocabulary, with its arguments.

The Triad config migration also copies triggers it never checks
(`src/config/migration_binding.nim`). That matters only to someone
migrating a current Triad config.

## h028

Sophia accepts key sequences, but Hagia's profile check and its Triad
migration take one chord for each bind (`src/config/profile.nim`).
Accept what Sophia's grammar accepts: two to four steps separated by
single spaces, and a `leader`. Nothing is needed from Sophia.

## h029

Hagia keeps one master ratio and one master count for every view, in
the global policy settings. Triad keeps them for each tag. The roadmap
recorded the difference when the keys were added on 2026-09-04 as "a
refinement worth making once something needs it".

h021 is what needs it. The width key now moves the master split, and it
moves it on every workspace at once: widening the master on one
workspace changes the layout of all the others. The weights h021 added
do not have the fault, since each window holds its own.

Move the ratio and the count to the view, with the profile's values as
the default for a new view. `master-ratio`, `master-count` and the
width key then act on the active view. This needs another checkpoint
version; an older checkpoint gives every view the global values it had.

## h030

`maximize-column`, `cycle-column-width` (both directions) and
`expand-column` still change a column's stored width in a layout that
does not scroll. Only a scroller shows that width, so the user sees
nothing until the layout goes back and the column has another size. h021
fixed the same fault for the resize keys.

A test on branch `test/hidden-scroller-column-keys` shows it for each of
the four actions in each of the 13 layouts that do not scroll. It fails
on purpose until this is fixed. The likely fix is the check h021 added,
`outputScrolls`; what the keys should do instead, if anything, is not
decided.

## Landed on 2026-12-26

| Task | Commit |
| --- | --- |
| h021 | `ef4bad783` |
| h025 | `298d00ee9` |
| h027 | `572946043` |
| h029 | `7c026223c` |

Each passed `nimble verify` on Linux. None was tried in a live session.

h027 does not cover the installed desktop. Sophia reads the shortcuts
itself and hands Hagia the policy section only, so a bind to an action
that does not exist is still first found by Sophia.

## Not determined

- Whether Sophia promises one layout space for every output's position.
  Hagia's code and tests assume it.
- Whether a monitor that is unplugged and plugged back keeps its output
  generation. That decides whether Hagia's per-window output preference
  survives without policy keys.
- Triad commits outside the output modules were classified from their
  messages and file lists, not from full diffs.
