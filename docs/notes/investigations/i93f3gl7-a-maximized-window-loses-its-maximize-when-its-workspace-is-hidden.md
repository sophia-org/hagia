---
id: i93f3gl7
date: 2026-09-20
kind: investigation
status: investigating
tags: [investigation, policy, adapter]
---
# A maximized window loses its maximize when its workspace is hidden

## Question

niltempus maximized Brave on workspace 2, switched to workspace 1 and switched
back. The window was no longer maximized. A column maximized with the other
binding survives the same round trip. Why do the two differ, and which of
them is wrong?

## Evidence

Reported from ordinary use on 2026-09-20, against the installed release. The
two bindings in `~/.config/sophia/desktop.kdl` are not what their names
suggest and the distinction matters:

| binding | action | where the state lives |
| --- | --- | --- |
| `Super+f` | `policy:toggle-maximized` | the window record's `maximized` |
| `Super+m` | `policy:maximize-column` | the column record's `fullWidth` |
| `Super+Shift+f` | `policy:toggle-fullscreen` | the window record's `fullscreen` |

So the report is about window maximize, not fullscreen. Only the window's
state is round-tripped through Sophia: `fullWidth` is a column fact that
nothing outside the policy model ever writes, which is the whole reason the
second binding survives.

This is a source-level reading, not a reproduction under instrumentation. It
explains both halves of what was observed and predicts that `Super+Shift+f`
survives the same round trip; if fullscreen also fails, this reading is wrong
somewhere and the session events log is the next evidence to take.

## Finding and resolution

`src/sophia/policy_adapter.nim` keeps `presentedMaximized`, the maximized bit
it last projected for each window, and consults it when a snapshot arrives:

```nim
let presented = (surface.currentStateBits and 2) != 0
var intentBits = surface.currentStateBits
if presented == adapter.presentedMaximized[window] and
    (surface.currentStateBits and 5) == 0:
  let retained = adapter.model.window(window).get().maximized
  intentBits = (intentBits and not 2'u16) or (if retained: 2'u16 else: 0'u16)
adapter.model.applyPresentation(window, intentBits)
```

The model's own `maximized` is retained only while the compositor's reported
bit is unchanged. A window whose view is not the active one receives no
placement, so the bit Sophia reports for it falls away while the value the
adapter remembers projecting stays true. The two then disagree, the retention
is skipped, and the raw snapshot bits are applied, which clears `maximized`
through `applyPresentation` and `setWindowPresentation`.

The guard cannot tell *the compositor stopped presenting this maximized
because its view is hidden* from *something unmaximized it*, and treats the
first as the second. The boundary at fault is the adapter's, not the model's:
the model held the right value and the adapter overwrote it with an inference
about a window that was not on screen to have an opinion about.

A repair has to distinguish those two causes rather than widen the retention,
because a window that a client really does unmaximize while off-view must
still come back unmaximized. The projection already knows which windows it
placed; a window it did not place has no presented state to compare against
and its model state should simply stand.

## Kitty workspace round trip, 2026-12-11

The installed Hagia was `2ba92d9`. Sophia committed Super+F on Kitty in
transaction 41 at 2558×1414. Transactions 42 through 45 selected workspaces
2, 3, 2 and 1. On the return, transaction 45 waited 2347 ms for matching
content and presented the same surface at 1266×1398. The wait ended before
the 4000 ms resize timeout. These events identify the unwanted resize. They
do not explain the time Kitty took to supply matching content.

Sophia builds the window's current assignment and both presentation bit
fields from committed placements. The offline regression echoes those fields
for each placement and clears them for omitted surfaces. With the shipped
adapter, hiding the workspace and reconciling an ordinary scene change lost
the maximize intent. Keeping the intent alone still produced a 780×952
return proposal in the 1600×968 fixture. The scroller selects the maximized
family from focus before it lays out the returning workspace.

The adapter now records a clear expected bit for omitted windows on affected
outputs. On returning to an active workspace with no current focus, Hagia
restores the most recent eligible focus before layout when that window is
maximized. The regression maximizes the second of three windows, leaves the
workspace, reconciles the hidden scene and returns. The first return proposal
retains the maximized bit and both the presented and requested dimensions.
The existing explicit unmaximize test exercises a change while visible.

Local receipts are in
`~/.local/state/sophia/development-evidence/workspace-maximize-Jm0dholW/`.
`workspace-events.log` holds the filtered live events. `red.log`,
`intent-only.log` and `green-final.log` cover the offline reproduction.

## Installed confirmation, 2026-12-11

niltempus confirmed that Kitty stayed maximized after switching workspaces
in release `niltempus-49964f2b87e6809f6fb9`. The running Hagia executable
matched the installed file from `3a3e0ec`. Super+F presented the window at
2558×1414. The same sequence through workspaces 2, 3, 2 and 1 then committed
without a resize hold. The return in transaction 13 required zero surfaces
to supply resized content. The journal measures the resize wait only.
The filtered rows are in `fixed-workspace-events.log` beside the earlier trace.

## Remaining work
- Check fullscreen separately.
- An explicit client unmaximize while hidden would need an independent
  request signal. The two placement-derived snapshot fields alone cannot
  distinguish that request from omission.

Open work is tracked as h001 in `todo.md`.

## Connections

- [Architecture](../../architecture.md) states the adapter boundary this
  finding is about: the adapter translates snapshots and projections and owns
  no policy, which is exactly what the retention guard quietly does.
