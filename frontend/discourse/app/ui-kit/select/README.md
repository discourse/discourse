# DSelect

Maintainer notes for the select engine and its two components, `DSelect` and `DSelectList`. They
describe how the code is split, the rules that cross files, and the decisions a future reader might
otherwise undo. For usage, read the
[selects guide](../../../../../docs/developer-guides/docs/03-code-internals/34-select.md), the
`Args` block in `d-select.gts` and `SelectEngineInit` in `-internals/engine/types.ts`.

## Architecture

The three public modules (`d-select.gts`, `d-select-list.gts` and `select-engine.ts`) are facades
over collaborators in `-internals/`. Consumers never import from `-internals/`; unit tests of a
collaborator may.

The engine holds what a select is and decides: its value and the rules for changing it, its
options, how held values resolve, its texts and its extensions. It never touches the DOM, focus or
services, and schedules only run-loop work, so extensions and unit tests can drive it without
rendering. The coordinators turn it into a control on the page: opening and closing, focus, ARIA
roles, announcements, which rows are mounted, and loading feedback. Most of what sets the two
components apart lives there, which is why each has its own presenter and interaction coordinator.

`SelectHost` joins the two. It builds the engine, the load feedback tracker, the windowed list
coordinator and the announcer, and passes the engine hooks (`onChange`, `requestClose` and the
announcer's callbacks). The engine can then report a change or ask to close without knowing about a
menu or a screen reader. The components build their own presenter and interaction coordinator.

A change that needs the DOM, focus or timing belongs in a coordinator. A rule that holds with no
screen at all belongs in the engine.

### Layout

`-internals/` has one folder per layer: `engine/`, `coordinators/` and `parts/`, plus
`modifiers/`. `parts/` holds only components. A file directly in a layer folder is shared by both
components. A `d-select/` or `d-select-list/` subfolder holds what only that component uses.

```
-internals/
  engine/
  coordinators/
    d-select/
    d-select-list/
  parts/
    d-select/
  modifiers/
```

Tests follow the same layout: `tests/unit/ui-kit/select/{engine,coordinators}/` and
`tests/integration/ui-kit/select/{d-select,d-select-list}/`.

- `engine/`: the headless layer behind `SelectEngine`. The engine stays the single stable
  identity, because extensions key on its instance.
  - `select-sources.ts`: reactive state, and the paged source with one `PagedQuery` per query.
  - `select-args.ts`: the call-site arguments read live, the few the engine is built around,
    and defaults that depend on several arguments.
  - `list-composer.ts`: the ordered `buildRows` compiler and row stamping.
  - `row-keys.ts`: the keys of the rows the engine builds itself.
  - `select-option.ts`: `selectOption` and the option class.
  - `resolved-option.ts`: the resolved option blocks receive for each value.
  - `value-resolver.ts`: value-to-record resolution and its caches.
  - `selection-updates.ts`: who may write during `control.update`.
  - `extensions.ts`: the `d-select-extensions` tiers and their steps.
  - `select-texts.ts`: text layers, defaults and validation.
  - `engine-control.ts`: the control an extension or an action option receives.
  - `types.ts`: the engine's public types, including `SelectEngineInit`, `SelectControl` and
    `SelectUpdateScope`.

  The selection operations, limits and the order of change events live on `SelectEngine` itself.
- `coordinators/`: component-side classes that render nothing. Each is built once and configured
  with the component's `args` and callbacks; none holds the component.
  - `select-host.ts`: builds the engine and the shared coordinators, and forwards changes.
  - `select-presenter-base.ts`: shared presentation and the options presenter contract.
  - `select-announcer.ts`: which screen reader announcement wins.
  - `windowed-list-coordinator.ts`: windowing, kept-mounted and sticky rows, jumps.
  - `load-feedback.ts`: loading timers and skeleton sizing.
  - `field-keyboard.ts`: keys in the query input that move between the field and its chips.
  - `select-paste.ts`: adds a parsed paste to a multi-select as an update.
  - `d-select/presenter.ts` (`DSelectPresenter`): `DSelect`'s variant and ARIA policy.
  - `d-select/interaction.ts` (`DSelectInteraction`): `DSelect`'s opening and closing, focus and
    pointer session.
  - `d-select-list/presenter.ts` (`DSelectListPresenter`): the same presentation for
    `DSelectList`.
  - `d-select-list/interaction.ts` (`DSelectListInteraction`): focus and the cursor for
    `DSelectList`.
- `parts/`: the rendering subcomponents. Parts receive the shared helper objects (`@engine`,
  `@presenter`, …) and add no wrapper DOM.
  - `select-panel.gts`: the search field, limit hint, strip, async list shell, listbox and rows.
  - `select-option-content.gts`: one option element.
  - `selection-strip.gts`: the held values listed inside the panel.
  - `multi-chips.gts`, `combobox-query-input.gts`, `held-value.gts` and `trigger-frame.gts`: the
    field pieces.
  - `d-select/single-trigger-display.gts`: what a single `DSelect`'s trigger shows.
- `modifiers/`: element modifiers the parts apply.
  - `keep-above-keyboard.ts`: the iOS keyboard correction.
  - `measure-placeholder.ts`: keeps a long placeholder whole beside chips.

## The engine's arguments

`new SelectEngine(args, hooks)` takes the call site's arguments and the host's callbacks
(`SelectEngineHooks`). `SelectHost` passes the component's own `args`.

- The engine reads `args` on every access, except the keys it reads once at construction. A
  direct consumer therefore passes an object whose changing keys read tracked state, such as a
  getter `get value() { return state.value; }`.
- Replacing an array must update tracked state. Editing one in place needs a tracked collection
  such as `trackedArray`. Untracked changes are unsupported.
- A record's value never changes in place. Lookups trust the index built from it.
- The engine memoizes the normalized held value across reads and list rebuilds. Glimmer
  invalidates it when its tracked inputs change.
- The public `value` is an id or `null` in single mode, and a frozen, de-duplicated array in
  multi mode.

## One resolved option per value

Several sources can describe the same value: the list, `@valueRecords`, a pick, a resolver's
answer. The engine merges what they say into one **resolved option** per value key, and every
surface shows that one: the row, the trigger, the chips, the selection strip and every block. The
data edges hand back its record: `@onChange`, the `change` extensions, `onReconfirm` and
`allowCreate`. The none option, the create option, text group headers and footers, and dividers
stand for no value key, so each of those rows resolves on its own.

### Which record a value stands for

One record answers for each key, wherever it is read. The first rule that knows the key wins:

1. `@valueRecords`: the caller holds these values, so its records are authoritative.
2. The local source (`@options`, or its builder), which is current and complete.
3. The extra options at an empty filter, such as an "All" entry.
4. The latest sighting: a pick once it is accepted, a resolver's answer, or any record on a loaded
   page. The newest wins.
5. The asking view's own option, for a key only a content step or a query-scoped extra adds.
6. The unresolved fallback.

A content step's output adds properties to held values but never their record. A held value only
a content step adds therefore still needs `@valueRecords` or a resolver. A copy of a record never
replaces it either; a copy's changed label, icon or description reaches the resolved option as an
explicit property.

### What it shows

`label`, `icon` and `description` are presentation. An explicit setting from any source wins, and
the sources complement each other: one that leaves a setting out erases nothing another set. On a
conflict the list wins, then `@valueRecords`, then the held pick, then the resolver's answer.
Within the list, `@extraOptions` win over a content step's output, which wins over the source.
Without an explicit setting, each is read from the record through `@labelField`, `@iconField` or
`@descriptionField`. An unresolved value derives no icon or description.

`disabled` and `onSelect` are behaviour of the value, merged the same way. `position` and
`divider` place a row, so they come from that row's own option. A disabled value can't be picked
from anywhere: a click, Enter, a paste, `control.select` or `control.selectMany`. A held disabled
value can still be re-confirmed and removed.

### The list and the held values

Content steps run in two views. The **list view** runs them on the displayed options under the
current query, and the query doesn't filter their output. The **held view** runs them at an empty
filter over the held values, so what a step adds to a held value reaches the closed trigger and the
chips. It never starts a load, and typing never changes what the held values show.

A single select lists its held value first even when no source has it, so the list always shows
what is chosen when it opens. A search lists only what it finds. The row needs only the held
record, so a paging source loads nothing for it, and the later page that has it neither moves nor
repeats it while the list is open.

Default filtering matches the label before content steps run: an explicit `label` setting on the
source's option, then `@labelField`. An explicit `@filterBy` still receives records.

### Options only the engine builds

The engine builds its own rows (the none and create options, unresolved fallbacks, text group
headers and footers, and dividers) as kinds no setting and no record field can produce, so a
caller's record is never mistaken for one. Grouping derives all structure itself, and a group's
action header or footer is the builder's own option, never a copy. `@options`, `@load` and
`@extraOptions` list only options a user can pick or run.

## Reloads and pending work

The engine compares every own key of `@loadContext`, and its value, with the snapshot of the
current query's request, including the key count. A new object with equal entries reuses the
settled list. A changed entry reloads while open, or on the next open when closed. A list counts as
closed once a close is requested, so a pick that changes the context as it closes the panel waits
for the next open. Open-list checks run after render and recheck that the list is open and the live context
before acting. Retained content keeps the context of its displayed rows apart from the request
being made.

A context change resets the source, restarts at the first page, and increments the reload nonce,
so an already-settled answer can't be reused. It also resets result announcement deduplication and
the roving seed of the non-typeahead variants. It keeps pending `update()` authority and unavailable held-value fallbacks.
`control.reload()` does the same and also evicts unavailable fallbacks so their resolution is
retried; resolved held records stay cached.

While a server query or a context reload is pending, keyboard activation is held, including the
debounce window and the skeleton before any row is mounted. Activation is not queued. Revealing
another page leaves activation available.

The create option, its `@allowCreate` check and its duplicate checks use the query whose options
are on screen. While a new query is pending, retained options keep the previous query's create
proposal.

### Accepted loading behaviour

These were reviewed and kept on purpose. Don't report or fix them without a new reason.

- **Reaching `@minChars` sends the first search without the debounce.** Below the minimum the
  panel shows only the hint and no list, so the search that reaches it mounts a new list, and
  `DAsyncContent` never debounces its first evaluation. Waiting there would need a second place
  that debounces, for one request per crossing.
- **An announcement can outlive the list it describes.** A result count, "More results loaded"
  or the hint can still be spoken after typing drops below the minimum, a new search starts or the
  list closes. Once a report reaches the a11y service it can't be recalled, and the screen reader
  can delay it further on its own, so tracking every queued report would add a lot and still
  guarantee nothing.
- **A list remounted during a reveal shows the full skeleton until the page lands.** This only
  happens when the menu moves between popover and modal while the next page loads. The new list
  asks for the page again and recovers by itself.

## Grouping and the flat listbox

`aria-posinset` and `aria-setsize` stay global across groups. Per-group numbering means nothing
without nested `role="group"` semantics, which a windowed flat list can't keep: the virtualizer
can't window nested group containers. Each option instead references its group's text header and
footer through `aria-describedby`, header first. The window keeps a group's text header and footer
mounted while any of its rows are mounted, so those references resolve for every published window.
For one run loop after an options change, a regrouped option can reference a header outside the
stale mounted set; assistive technology reads that as no description for that moment.

With a `@load` source the last group's footer waits until no more options can load, so a page that
continues the group adds options above a footer that isn't there yet. Across pages a builder must
keep each boundary's presence and kind; a development warning flags a change, since it would shift
rows already shown.

## Why the panel is portaled

The overlay is a `DMenu`, so on desktop float-kit teleports the panel into a portal outlet near
the document root rather than rendering it beside the trigger. That is deliberate. The portal lets
the panel escape the `overflow` clipping and stacking context of whatever contains the field, and a
combobox has to work inside modals, the composer, the sidebar, admin tables and chat. A list
rendered inline needs a fix at every call site whose container clips it.

Inside a modal dialog the panel renders in the dialog's own outlet instead (`DModal` provides one,
marked `data-float-outlet`). Screen readers often ignore everything outside an open `aria-modal`
dialog, so a panel in the page's portal could be silent.

Rendering near the trigger (float-kit's `portalOutletElement`) was evaluated and rejected. It
would make the tab order correct for free, but it brings the clipping back. `@inlineTabOrder` pays
that cost instead: it makes the portaled panel take part in the tab sequence as if it were inline.
Tab leads into the panel's own controls and, past the last one, continues from the trigger.

Two things to know when testing this area. float-kit renders floats in place under tests
(`DFloatPortal`, `@inline ?? isTesting()`), so a component test sees no portal. A float-kit test
that renders `DMenu` directly can force one with `@inline={{false}}` plus an outlet (see
`tab-order-inline-test.gjs`). What no component test can reach is a browser adopting a scroll
container as a tab stop: such an element reports `tabIndex === -1` and matches no focusable
selector, so `tab()` skips it either way. That one assertion needs a real browser.

## Touch screen readers

Touch screen readers ignore `aria-activedescendant`. When a session starts on iOS or Android and
the capabilities service's `isTouchScreenReader` is true, the session moves real focus through the
results instead: the input points at no option, no option is pre-activated, and a pick doesn't
pull focus back to the input.
