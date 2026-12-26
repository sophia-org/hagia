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
All of it is work in Hagia; none needs a change in Sophia. Each task
below is done when Hagia behaves as Triad does for it, with a test.

Not in scope, because each needs a Sophia change first: naming an output
by connector or by make and model, key sequences in binds, and workspace
changes asked for by a shell.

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
restore). Hagia has only steps of the one master ratio.

## h022

Triad's fullscreen and maximize follow niri: the window stays
screen-sized when it loses focus, takes its own column, and leaves that
state when it floats (`5886fd0`, `12b3d9b`, `6b75bcd`). Hagia still uses
the rule from the baseline, which applies only while the window is
focused. Read this beside the open task on a maximized window in a
hidden view.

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
| Binds fire under every keyboard layout | `c726aed` | Sophia. Whether Sophia has the fault was not checked |
| Key sequences such as `Super+o,w`, with a panel of the follow-up keys | `4604d5e` | Sophia's shortcut authority, then the profile grammar |
| The fallback config binds keyboard resize | `f3de399` | Hagia's default profile, with h021 |
| `bsp-preselect-cancel` is bound in the dwindle layout | `a833e4c` | Hagia's default profile, if the action exists |
| The hotkey overlay lists every key bound to a command and matches aliases | `0c2a16a`, `afc0071` | Shell work; Hagia supplies the names |

This task covers the Hagia rows: validation with positions, and a
default profile that binds what Triad's binds wherever Hagia has the
action. Compare `examples/config/default.kdl` with Triad's default
config bind by bind, and list each Triad bind as carried over, already
present, or waiting on a named action or on Sophia. The rows that wait
on Sophia need tasks in Sophia's queue.

## Not determined

- Whether Sophia promises one layout space for every output's position.
  Hagia's code and tests assume it.
- Whether a monitor that is unplugged and plugged back keeps its output
  generation. That decides whether Hagia's per-window output preference
  survives without policy keys.
- Triad commits outside the output modules were classified from their
  messages and file lists, not from full diffs.
