# The Policy Action Vocabulary

Hagia's action catalog is the list of things a keybinding can ask the window
manager to do. It grows; the wire it travels on does not. This document is the
rulebook for growing it, written once so every later tranche follows the same
shape.

## Why the wire never blocks a new action

`sophia_wm_v1` is a work in progress whose revisions advance, but adding
spatial commands to Hagia needs no revision at all. The protocol carries an
*opaque* action catalog: Hagia sends up to 256 entries of
`(ordinal, session slot, name)`, Sophia binds triggers to names it never
interprets, and a shortcut arrives back as the ordinal Hagia chose. Meaning
lives entirely on this side. The transport carries the vocabulary without
knowing it, and the protocol's direction rule — client to server, additive
forever — is exactly the direction a new action travels.

Command meaning stays Hagia-internal: an enum entry, a reducer arm, model
operations and a profile binding. Some commands depend on negotiated generic
Sophia mechanisms, such as presentation instances for overview.

## The rules

### 1. Ordinals are append-only

`src/types/actions.nim` holds the enum, and its ordinals are a stable wire
contract: recorded profiles, policy traces, and the conformance corpus all
name actions by number. Never renumber an action, never reuse a retired
ordinal, and never leave a gap. The catalog is a contiguous prefix from 1;
`installConfiguration` selects the prefix supported by negotiated capabilities.
New actions append at the end.

The ceiling is 256 actions. Hagia uses 195.

### 2. Names are Hagia's, not Triad's

An action's `profileName` is the semantic string Sophia binds against. New
actions get names that describe Hagia's model — `focus-column-next`, not
Triad's `focus-right`. Triad's spelling belongs in one place only: the
migration classifier, which maps the old string to the new action and reports
it as *transformed*. A migrated profile is rewritten into Hagia's vocabulary;
Triad's strings never become Hagia's.

A bind must give a name exactly as registered, argument included:
`focus-workspace 3`, never `focus-workspace 03`. `hagia config check` refuses
any other `policy:` target and reports the action with the file and line of its
bind. A pointer bind takes `move` or `resize` only.

### 3. Actions carry no arguments

An action is a bare ordinal, so a parameterized Triad command becomes one of
three things:

- **A pair of step actions.** `resize-width <delta>` is already `growColumn` /
  `shrinkColumn`; `adjust-gaps <delta>` follows the same shape, with the step
  size read from config rather than the binding.
- **A bounded family of slots.** Where Triad takes a name or index, Hagia
  declares the set in config and gets one action per slot — the idiom the nine
  view slots already use. Named scratchpads work this way.
- **A preset cycle.** Absolute setters like `master-ratio <v>` become a
  `cycle-…` action stepping through a list declared in config.

Raw client identities stay out of the catalog. A shell switcher activation
arrives through the broker. A WM presentation action instead carries an opaque
target Hagia previously published; Sophia ties it to actual presented state,
and Hagia resolves it back to its private selection.

### 4. Registered is not the same as bound

Every supported action is registered with Sophia on connect. The shipped
profile binds only the keys a new user expects; the rest appear as commented
lines in `examples/config/default.kdl`. Registering costs nothing and keeps a
user's own binding one uncomment away.

### 5. A command's authority decides whether it can be an action at all

Only spatial policy belongs here. Triad commands whose authority is elsewhere
stay elsewhere and are recorded as such by the classifier: metadata-bearing MRU
listings are shell state, screenshots need a capture portal grant, spawning
and locking are session capabilities, pointer warping and keyboard layout are
input authority. These are not gaps in Hagia; they are other components' work.

Overview layout, navigation and selection are WM policy. The actions at
177–185 require `surface_instances` and `presentation_actions`; an older Sophia
receives the existing catalog prefix through 176. The profile's Super+O binding
names `policy:toggle-overview`. Modal arrows, h/j/k/l, Return, Escape and Page
Up/Down are published with the overview, and only Sophia's presented-input
owner can activate them. Pointer selection uses `overview-confirm` with an
exact published target; keyboard confirmation uses target zero.

## Native tabbed layouts

`frame-tree`, `notion`, and `i3` (`split-tree`) now have persistent private
model state and project only the active leaf or subtree. Their bar geometry
and opaque membership use Sophia's revision-3 extension lane. Narthex receives
sanitized descriptors through shell revision 2, and Sophia renders them using
its GPU composition path. No metadata enters Hagia.

See [native tabbed layouts](tabbed-layouts.md) for the actions, checkpoint
migration, empty-cell behavior, and explicit exclusions. Shell unavailability
leaves inert numbered bars while keyboard layout control continues.

## Adding one

1. Append the enum entry in `src/types/actions.nim`.
2. Add its `profileName` arm and, if it is a reducer action, its `applyAction`
   arm in `src/policy/actions.nim`. Session capabilities instead get a slot in
   `sessionOperationSlot` and must stay out of the reducer.
3. Put the behavior where it belongs: index mutations in `src/entities`,
   decisions in `src/systems`, geometry in `src/policy/projection.nim`. The
   reducer arm should read as one call.
4. Flip the Triad command's row in `src/config/migration_command.nim` from
   `excluded` to `transformed` in the same commit, naming the new action.
5. Bind it in `examples/config/default.kdl`, or add it commented, and update
   the binding counts pinned in `tests/tfoundation.nim`.
6. Add a reducer test and a migration test.

## One intent, one action

Triad implemented frame-tree, split-tree, and BSP as three substrates, so it
grew three names for the same thing — `frame-split-horizontal`,
`split-tree-split-horizontal`, `dwindle-split-left` — and scoped the chord to
a layout block to tell them apart. The layout block was compensation for the
fragmentation, not a feature.

Hagia runs one tree for all four tree layouts, so it names the intent once.
`split-left`, `split-right`, `split-up`, and `split-down` read the active
layout: a tree that splits eagerly opens the new cell on the named side, and
a dwindle view aims where the next window lands, cancelling if the same
direction is pressed twice. One binding covers every tree layout, and nothing
needs a per-layout binding scheme.

The rule this illustrates: **an action names what the user wants, not which
implementation answers.** Before adding an action, check whether an existing
one already means it somewhere else; if it does, teach that one to dispatch.

### Superseded aliases

`frameSplitHorizontal`/`splitTreeSplitHorizontal`,
`frameSplitVertical`/`splitTreeSplitVertical`,
`frameSplitToggle`/`splitTreeSplitToggle`,
`frameFocusParent`/`splitFocusParent`,
`frameFocusChild`/`splitFocusChild`, and
`splitTreeHorizontal`/`splitTreeDefault` are pairs that reduce identically.
They stay registered because ordinals are append-only and a recorded profile
may name them, but the shipped profile and the Triad migration both use the
directional family instead. Six ordinals of 256 is a cheaper price than
renumbering.

## Native application launcher

`sessionApplicationLauncher` is append-only ordinal 176 and maps to session
operation slot 7, `application-launcher`. It opens the configured native shell
menu. The reducer refuses it as a spatial action. Hagia receives no application
catalog, command, query or launch grant. Bind `session:application-launcher` only
after Sophia selects a catalog and a capable native shell.
