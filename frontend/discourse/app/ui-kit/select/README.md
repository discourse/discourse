# DSelect

A headless selection engine (`select-engine.ts`) plus two public components
(`d-select.gts` and `d-select-list.gts`) that together replace the legacy select family. The engine owns state,
filtering, paging, value resolution, and the rows it renders; the component
renders a WAI-ARIA combobox/listbox around a virtualized option list and forwards keyboard,
pointer, and overlay behavior. Consumers stay controlled: the parent owns `@value` and applies
what `@onChange` reports.

DSelect lists **options**, the things the user chooses among (see
["Naming collection arguments"](../../../../../docs/developer-guides/docs/03-code-internals/02-ui-kit.md#naming-collection-arguments)
in the ui-kit guide for why it's `@options` and not `@items`). Pass your **records** as they
are, and each becomes an option. To give one settings, wrap it:
`selectOption(record, { disabled: true })`. A wrapped record is still an option, the way
`<option disabled>` is still an option. `@onChange` and the change callbacks hand back records.
The `:option`, `:selection` and `:unresolved` blocks receive the resolved option; read your record
through `option.record`. How the select is set up is its
**config**. Rows (options, dividers and group headers as drawn) are internal.

See the arg reference in `d-select.gts` (`Args` block) and the engine's inputs in
`select-engine.ts` (`SelectEngineInit`).

`new SelectEngine(args, hooks)` takes the call site's arguments and the host's callbacks
(`SelectEngineHooks`). The engine reads `args` on every access, except the keys it reads once at
construction, so a direct consumer passes an object whose changing keys read tracked state, such
as a getter `get value() { return state.value; }`, or fixed values. Replacing an array must
update tracked state; editing it in place requires a tracked collection such as `trackedArray`.
Untracked changes are unsupported, and a record's id must never change in place. The engine
memoizes the normalized held value across reads and list rebuilds, and Glimmer invalidates it when its tracked inputs change. `SelectHost`
passes the component's own `args`. The public `value` remains an id or `null` in single mode and
a frozen, de-duplicated array in multi mode.

### Test and styling hooks

These attributes are a stable contract for tests and styling. Options expose
`data-value` as their record's value converted to a string and `data-name` as the configured
label. The none option has an empty value; the create option uses the record `@createOption`
returns for its value and name. Resolved chips expose their held record's `data-value` and
`data-name`; loading skeleton chips carry neither attribute.

The `.d-select` root always exposes `data-value` and `data-name` as comma-separated held ids
and selection labels in held order, or empty strings when nothing is held. Unresolved ids
retain their values and use the engine's fallback selection labels. Both attributes follow
the selection reactively without starting additional async resolution.

The root also always exposes a unique `data-select-id` that stays stable for the instance's
life. Its `.d-select__panel` carries the same value whenever mounted, including loading,
empty, error, minimum-query-length and mobile modal states. No panel is mounted while closed.

The panel is portaled, so styles on the root never reach it. Its overlay, `.d-select__content`,
carries a `--kind-<kind>` modifier when the select has a `@kind`, which is how a recipe or theme
styles one kind's panel, for example `.d-select__content.--kind-select-tag-filter` to set
`--d-select-menu-min-width`. A caller that needs one panel styled, for a select inside a surface with its own colors or
stacking, passes `@contentClass`, which lands on the overlay and the mobile modal.

Tests drive a select through these hooks with `dSelect()` (actions) and `assert.dSelect()`
(checks) from `discourse/tests/helpers/ui-kit/select/d-select-helper` (which registers
`d-select-assertions`), and with `PageObjects::Components::UiKit::DSelect.at`
in system specs.

## Options and records

```js
import { selectOption } from "discourse/ui-kit/select/select-engine";

const options = [
  { id: 1, name: "Apple" },
  selectOption({ id: 2, name: "Banana" }, { disabled: true }),
];
```

An option's settings are what it does beyond standing for its record:

- `label`: the option's name, in place of the record's `@labelField`. `""` names it nothing.
- `icon`: a glyph drawn before the option's name, in place of the record's `@iconField`. `""`
  draws none.
- `disabled`: the option is listed and reachable with the arrow keys, but can't be picked.
- `description`: secondary text drawn under the option's name and referenced through
  `aria-describedby`, never part of its name. It replaces the record's `@descriptionField`, and
  `""` draws none.
- `position`: `"sticky"` or `"end"` (see [Position](#position)).
- `divider`: `"before"` or `"after"` (see [Dividers](#dividers)).
- `onSelect(control, record)`: makes the option an action. Picking it runs the callback with
  the select's [control](#the-control) and the record it was written for, and selects nothing.
  It keeps the overlay open unless it calls `control.close()`.

`option.with(settings)` returns an option for the same record with the settings merged, where
`undefined` keeps a setting and `null` clears it; `selectOption(option, settings)` does the
same. `option.settings` holds what an option was given, so a recipe that builds its own record
from a caller's carries them over with `selectOption(ownRecord, option.settings)`. An
`onSelect` stays bound to the record it was written for, so it still receives the caller's
record. An unknown setting, or a `position` or `divider` value other than those above, asserts
in development.

Read an option's state through `option.disabled`, `option.description`, `option.position`,
`option.divider` and `option.action` (whether it has an `onSelect`), and tell the engine's own
options apart through `option.create` and `option.none`.

### Reading records

Extensions and blocks receive options, so read a record's data through `option.record`:
`option.record.name`, never `option.name`. In typed code a forgotten `.record` fails to
compile, because a `SelectOption` is not a `SelectRecord`. In JavaScript nothing catches it:
`option.name` is simply `undefined`. There is no development guard for it, because test
tooling reads arbitrary keys off objects. `recordOf(entry)`, exported from `select-engine.ts`,
returns the record behind an entry, wrapped or not.

A listed record is never copied or mutated, so `option.record` is the object you passed.

### Records never carry behaviour

A record's own fields never change what its option does. A bare record is an option with no
settings: its value and its label, nothing else. A `disabled`, `description`, `onSelect` or
`sticky` field on a record is plain data; only `selectOption` settings make an option disabled,
described, positioned or an action. Development builds warn once per select when a bare record
carries an `onSelect` function or a `sticky` field, since that almost always means an option
that should have been wrapped.

The same holds wherever an option-like is accepted: `@options`, a loader's `{ options }`,
`@extraOptions`, `@createOption`, content and load steps, group builders, `@parsePaste` and the
control's `select` and `selectMany`. Development builds also assert when an entry has neither
its value nor its label field (an option spread into a plain object loses its record), when
the same record object is listed twice, when a loader still answers `{ items }`, and when
`@options` is neither an array nor a function. A repeated non-null value keeps the first
option.

### Position

`position` here is the option setting. A record field of the same name, such as a category's
numeric `position`, is data and moves nothing.

- `"sticky"` options lead the list, ahead of the none option and the extra options, and stay in
  view while the list scrolls. They stay outside groups and keep their relative order. They
  remain options in the same listbox and take part in keyboard navigation.
- `"end"` options follow everything else, after the last group and its footer, and take the
  last indices. While a paged source can still grow and other options are shown, they wait
  for its last page. They are still counted in `aria-setsize`, as a pinned sticky option is,
  so the size never jumps when they appear. With an empty query and nothing else to show,
  they show, so the list stays mounted and can page. Under a query they never show alone, so
  typing a non-match reaches the empty state and Enter can't run an end action.

An option's index is its place among the options (`aria-posinset`); dividers and text group
headers and footers take none. Positioned options can come from `@options`, a loader,
`@extraOptions` or a content step. An `@options` entry is filtered by the query like any other;
extra options and options a content step returns are not. Positioned options are never grouped
and never hold back a group's footer. A group's action header or footer stays where its group
puts it, whatever its `position`.

### Dividers

`divider: "before"` or `"after"` draws one rule between an option and its neighbour on that
side. A gap holds at most one rule: a group's splitter wins, then the next option's
`"before"`, then the previous option's `"after"`. No rule is drawn at either edge of the list,
at the seam after the last sticky option (which draws its own edge), or before a text group
header (which draws its own border); one is drawn before an action header. A rule exists only
while its option is shown, stays pinned with the sticky options when it sits between two of
them, and takes no index. Dividers are presentational: the keyboard and the pointer pass over
them.

`@extraOptions` is a function of the filter snapshot and the config, so an end action with a
rule above it reads:

```js
@action
extraOptions(snapshot, config) {
  return [
    selectOption(
      { id: "remove", name: i18n("my_theme.remove") },
      {
        position: "end",
        divider: "before",
        onSelect: (control) => {
          control.close();
          this.args.onRemove();
        },
      }
    ),
  ];
}
```

## One resolved option per value

Several sources can describe the same value: the list, `@valueRecords`, a pick, a resolver's
answer. The select merges what they say into one **resolved option** per value key, and every
surface shows that one: the row, the trigger, the chips, the selection strip and every block
(`SelectResolvedOption`). The data edges hand back its record: `@onChange`, the change
extensions, `onReconfirm` and `allowCreate`. The none option, the create
option, text group headers and footers, and dividers stand for no value key, so each row of those
kinds resolves on its own.

### Which record a value stands for

One record answers for each key, wherever it is read. The first rule that knows the key wins:

1. `@valueRecords`: the caller holds these values, so its records are authoritative.
2. The local source (`@options`, or its builder), which is current and complete.
3. The extra options at an empty filter, such as an "All" entry.
4. The latest sighting: a pick once it is accepted, a resolver's answer, or any record on a
   loaded page. The newest wins.
5. The asking view's own option, for a key only a content step or a query-scoped extra adds.
6. The unresolved fallback.

A content step's output adds properties to held values but never their record, so a held value
only a content step adds still needs `@valueRecords` or a resolver. A copy of a record, from a
content step, never replaces it either; a copy's changed label, icon
or description reaches the resolved option as an explicit property. A caller that needs a rich
held record before the list loads passes it through `@valueRecords`.

### What it shows

`label`, `icon` and `description` are presentation. An explicit setting from any source wins,
and the sources complement each other: one that leaves a setting out erases nothing another set.
On a conflict the list wins, then `@valueRecords`, then the held pick, then the resolver's answer.
Within the list, `@extraOptions` win over a content step's output, which wins over the source.
Without an explicit setting, each is read from the record through `@labelField`, `@iconField` or
`@descriptionField`. `@iconField` and `@descriptionField` have no default, so a record's `icon`
or `description` field draws nothing until it is named. An unresolved value derives no icon or
description, and its label follows the select's fallback naming.

`disabled` and `onSelect` are behaviour of the value, merged the same way. `position` and
`divider` place a row, so they come from that row's own option. A disabled value can't be picked
from anywhere: a click, Enter, a paste, `control.select` or `control.selectMany`. A held
disabled value can still be re-confirmed and removed.

### The list and the held values

Content steps run in two views. The **list view** runs them on the displayed options under the
current query, and their output is not filtered by it. The **held view** runs them at an empty
filter over the held values, so what a step adds to a held value (an icon, a label) reaches the
closed trigger and the chips. It never starts a load, and typing never changes what the held
values show.

A single select lists its held value even when no source has it, before the source's options and
marked as selected, so the list always shows what is chosen when it opens. A search lists only
what it finds. The row needs only the held record, so a paging source loads nothing for it, and the
later page that has it neither moves nor repeats it while the list is open. A value that nothing
resolved is not listed. A multi-select shows its held values as chips instead.

Default filtering matches the label before content steps run: an explicit `label` setting on
the source's option, then `@labelField`. An explicit `@filterBy` still receives records.

## Creating options

`@allowCreate` and `@createOption` enable creation from the query. The create option always
comes after the sticky, none and extra options, before the source's options and their group
headers. With ordinary source options, typing a partial match and pressing Enter creates the
typed text (for example, "jav" creates "jav").

The create option, its `@allowCreate` check and its duplicate checks use the query whose
options are on screen. While a new query is pending, retained options keep the previous
query's create proposal, including for debounced local sources. The live `@minChars` gate still
hides the list below the minimum.

Creation is suppressed when a loaded option's label matches the typed text case-insensitively,
or when the key of the record `@createOption(filter)` returns matches a loaded option's key.
Comparing keys normalizes numeric and string ids. The typed text matching an option's raw value
alone does not block creation; `@allowCreate` can impose additional rules.

`@createOption(filter, config)` returns the record the create option stands for, or that record
wrapped with settings. Name the record by its value text, without an "Add" prefix: the engine
makes it the create option, draws a plus icon and renders `d_select.create_option`
("Add “%{label}”") around that label. An `icon` setting replaces the plus. The `data-name` hook
remains the record's label, and a consumer `:option` block overrides the option's content.

Until something is typed, a line above the options says that the list takes new values (the
`typeHint` text). An added value is still listed when the list reopens, as described in "The list
and the held values". This needs `@createOption` to return the held value's own key when it is
given that value.

## Choosing a variant

- **`static`** for a fixed list of fewer than 10 options. It has no search field. Typing a letter
  moves to the next option whose name starts with it, and further letters narrow the match.
- **`typeahead`** (the default), or **`button`** where the trigger must stay a button, for 10
  options or more, and for any list that grows with the site's data (groups, locales, records).

A site setting that names a handful of records, such as a short list of user fields, also makes a
`static` list.

The variant doesn't change with the number of options. A list that crossed the threshold would
change its role and keyboard model when an admin added an option.

## In a FormKit form

A FormKit field renders `DSelect` through `@type="select"`, with `@options` or a curried recipe in
`@recipe`. The field passes the id, the label and description ids, the required, invalid and
disabled states, `@multiple`, the none option and `@onChange`, so a call site doesn't wire them.
The FormKit guide's Select section
(`docs/developer-guides/docs/03-code-internals/22-form-kit.md`) lists the arguments; a recipe
used there forwards `FORM_FIELD_ARGS` (see [Recipes](#recipes)).

## Width

A select that takes typing or holds several values fills its row, and one whose trigger is a
button holding one value is as wide as that value. The call site's stylesheet sets the limit:

- A multi-select fills the row up to `var(--form-kit-max-input)`, so its chips don't wrap early. In
  a modal it fills the row. FormKit fields do this by themselves; elsewhere the area's stylesheet
  sets `width: 100%; max-width: var(--form-kit-max-input)`.
- A toolbar, a filter bar, a table cell or a field that shares its row keeps a narrower width.
- A single select that needs a fixed width uses `--form-kit-medium-input` or
  `--form-kit-large-input`, not a number of its own.

## Compact triggers

`@maxVisibleChips={{N}}` limits a multi-select trigger on every variant and device.
Zero shows the held count; a positive N shows the first N chips followed by `+K` for
those hidden. The badge is decorative (`aria-hidden`) and clicking it opens the panel
through the trigger. The controller's accessible name becomes “Label, K selected”,
including zero; desktop typeahead puts that name on its input, other variants on the root.

Button, static and mobile trigger chips are always display-only. Desktop typeahead
chips stay removable unless `@maxVisibleChips` is set. Display-only chip labels remain
exposed to assistive technology. Every display-only trigger references a visually hidden
list of **all** held labels in `aria-describedby`, merged with `@describedBy`, even when
locked. The list sits outside the named root so disabled fields still expose their labels.
The chips and that list share one resolution of the held values, and the resolver joins
requests already in flight, so the same ids are never fetched twice.

## Captions

The `caption` text draws a word at the start of the trigger that names the control and stays
whatever is held: `Sort  Latest`, `Attributes  [Placeholder] [Required]`, or with
`@maxVisibleChips={{0}}` the menu-like `Attributes  2`. It names the control the way
`@ariaLabelledBy` does, so the trigger reads the caption and then the held value or count, and
`ariaLabel` is not needed.

- With nothing held, a trigger without an input shows the caption alone, in place of the
  placeholder. A desktop typeahead draws it before the chips and the input, keeps the input's
  placeholder, and focuses the input when the caption is clicked.
- A static trigger's contents are read as its value, so the caption is hidden from that reading
  and is heard once, as the name.
- It can't be combined with `@ariaLabelledBy`, which would give the control a second name, or with
  `@iconOnly`, which leaves no room for it. Development builds assert on both.

## Inside a menu

A select that sits in a dropdown menu, next to the menu's buttons, passes `@menuItem={{true}}`.

- The trigger is drawn like the menu's other items: the same icon box, gap and padding, with the
  `caption` text above the value and the caret where a button's suffix icon sits.
- The list opens beside the row like a submenu, on the side the text reads toward, unless
  `@placement` says otherwise. The arrow toward the list opens it and the one back toward the row
  closes it; Up and Down don't open it, and they wrap around inside the open list.
- A menu that opens its own submenus gives them a group identifier, and the select passes the same
  one as `@menuGroupIdentifier`, so only one of them is open at a time.

## Changes and picks

Three callbacks report selection, each with `(value, records, change)`. A single select passes
one id and its record; a multi-select passes arrays. `change` is `{ reason, config }`, and
`reason` is `"clear"` for a clear.

- `@onChange` is about the value: it gets the whole next value whenever it changes. Picking the
  held value again changes nothing, so it isn't called.
- `@onSelect` is about picks: it gets the values picked, a held one picked again included. A
  pasted or `selectMany` batch is one call with every distinct value it picked, held ones
  included and refused ones left out. The none option is no value and reports no pick.
- `@onDeselect` gets the values that left the selection, however they left: removed, cleared,
  or replaced by a single select's new pick.

They follow the commit. A change runs `@onChange`, then `@onDeselect`, then `@onSelect`, and a
change that `change` middleware vetoes, or that a newer one supersedes, calls none of them. A
re-pick changes nothing, so its `@onSelect` runs at once. Picks made through the control or an
update scope are reported like any other.

## Held values that can't be removed

`@lockedValues` lists held ids of a multi-select that no change may drop, matched like any held
id (so `3` locks `"3"`, and `@normalizeKey` applies). It is for values the caller always keeps,
such as groups a setting requires.

- Removing a locked value does nothing, from a chip, the strip, an option, the keyboard, an
  action option, an extension or `control.update()`.
- "Clear all", `clear()` and Backspace or Delete on a static root remove the other values and keep
  the locked ones, with `reason: "clear"`. With only locked values held, the clear button hides and
  clearing does nothing. A partial clear is announced by what it removed.
- Locked chips and strip items show a lock in place of ×, keep their button and its class so
  arrows still reach them, and carry `aria-disabled="true"` and a `--locked` modifier. Their
  options stay selected but disabled, described by the locked hint.
- The list must be part of `@value`. The select never adds a locked value: the caller keeps it in
  its value, as the legacy `mandatoryValues` callers already do. Development builds assert when the
  list isn't an array, isn't held, or is given to a single select; production behaves as if only
  the held ids were given.

## The panel field

Wherever the list stays visible (a button select's popup, the mobile modal, and
`DSelectList`), the panel has a search field. Held chips sit inside it, before the caret,
where the options alone cannot show every held value: in the mobile modal, which covers the
trigger; for an async source, whose loaded page may lack them; with `@hideSelected`; and
always in a multiple `DSelectList`, which has no trigger. Elsewhere, such as a local desktop
popup, the selected options and the trigger's chips already show them, so the field holds only
the input. A single `DSelectList` holds only the input too: its selected row shows the value.
`@panelChips={{true}}` opts such a popup into field chips. While a panel lists the held
values, a button or static trigger shrinks to one line reading "N selected" instead of
repeating them. The field is a single Tab stop. Its input is a search field (`type="search"`, no role) that drives the
listbox through `aria-activedescendant`, with `aria-autocomplete="list"` and
`aria-controls` while a listbox is rendered. Only the desktop typeahead trigger, whose list
opens and closes, keeps `role="combobox"`.

From the input:

- Up/Down, PageUp/PageDown and Enter move through and pick results. While the list is open,
  Enter never reaches a form around the select, even on a disabled option or an empty list.
- Home/End and Left/Right move the caret and clear the active option, so screen readers read
  the text again. Up or Down brings the option back.
- Left at the start of the input enters the chips (Right in right-to-left pages).
- Backspace on an empty query removes the last held value, or clears a single value. When the
  last one can't be removed (see "Held values that can't be removed"), it focuses that chip
  instead, or opens the strip at it. A multi-select field without chips leaves the selection
  alone on both keys, so nothing is removed out of sight.
- Escape closes a popup or modal. In `DSelectList` it clears a non-empty query and
  otherwise leaves Escape to the containing panel.

From a chip:

- Left and Right move between chips; moving past the last one returns to the input.
- Backspace or Delete remove the chip. Focus moves to the previous chip, or the next one,
  before the chip goes, so it never falls to the page. Removing the only chip returns focus
  to the input.
- Enter, Space or a press remove the chip and return focus to the input.
- Tab and Shift+Tab leave the whole field.

Adds and removals are announced (“Added X”, “Removed X”). While a chip has focus, no
result option shows as active. Locked chips keep focus but carry
`aria-disabled="true"` and cannot be removed. Keyboard chip names lead with the label and
include the removal hint; touch names say “Remove X”. A chip that can't be removed is named
by its label and the locked hint on every device.

Touch screen readers ignore `aria-activedescendant`. When a session starts on iOS or Android
and the latest interaction carried no key or pointer press (a screen reader's double-tap
or focus move), that session moves real focus through the results instead: the input
points at no option, no option is pre-activated, and a pick does not pull focus back to the
input. The shared `ui-kit/select/-internals/coordinators/interaction-modality` tracker records that signal.

The input keeps a minimum width and wraps onto its own line rather than shrinking. The
field scrolls within `--d-select-field-max-height` (default `8em`) and keeps the focused
chip or the caret line in view. Remove targets are at least 24px, and 44px on touch and
in the modal. The whole panel has a height budget (`--d-select-panel-max-height`, default
`min(32em, 70dvh)`); the results take the remaining space and remeasure when the field
wraps. Clicking a label that wraps the field focuses the input, never a chip.

Two surfaces keep a separate selection strip instead:

- **The static variant** has no search. In the modal or with a server source it keeps a
  strip; a desktop static list with local `@options` shows held values as checked options
  instead.
- **A capped desktop typeahead** (`@maxVisibleChips`) lists every held value in a strip
  in its panel. Left at the start of the input opens the panel and focuses the strip's
  last chip; Tab from the input enters the strip, and Up/Down or Shift+Tab return to the
  input. The strip scrolls within `--d-select-strip-max-height` (default `8em`).

Closing clears only a panel/modal input captured for that session; persistent desktop
controllers remain registered. Escape from the panel returns focus to the connected
desktop typeahead trigger input, or the focusable trigger root for other variants, never
a panel input.
Existing desktop trigger chips retain focus across Escape. Closing because focus left the
field preserves the outside control's focus.

## Loading inputs and keyboard activation

Keep `@load` stable for the component's lifetime. Pass its reactive inputs in a plain object
through `@loadContext`, for example `@loadContext={{hash categoryId=this.categoryId}}`.
The loader receives a shallow, frozen snapshot as `opts.context` alongside `opts.config`;
`spec.load` extensions receive that same snapshot as `context.loadContext`. Every page and
retry of one query uses the same snapshot. An array entry compares by its elements, so a call site
may derive an equal array on every render (`@exclude` rebuilt after each pick) without reloading;
an array changed in place still counts. Other values, including nested ones, compare by identity.

`@load(query, opts)` returns an array of records or options, or
`{ options, total?, hasMore?, cursor? }`.
Paged sources receive the raw source `opts.offset`, a page-size `opts.limit` hint, and a 1-based
`opts.page` for an endpoint that pages by number. `opts.page` counts settled pages, barren ones
included; a failed or abandoned page is asked again under the same number.
The engine passes an opaque response `cursor` unchanged as the next request's `opts.cursor`.
Only a successful, current-query page advances it; a failed page keeps the previous cursor,
and a filter change or reload clears it, as it restarts `opts.page` at 1. A `spec.load` wrapper
must forward `(query, opts)` and preserve the response metadata, including `cursor`.

Server lists have no ceiling by default. Set `@maxLoaded` to stop at that many unique
loaded options and show the filter-to-narrow hint when results remain or options were discarded.
Virtualization bounds mounted rows independently of the number loaded. A response with
`hasMore: false` ends paging; otherwise `hasMore: true` or a larger `total` permits another
page. Two consecutive pages that add no unique options stop paging even if the source claims more.

The engine compares all own keys and their values with the current query's request snapshot,
including the key count. A new object with equal entries reuses the settled list. Changed
entries reload while open, or on the next open when closed. A list counts as closed once a
close is requested, so a pick that changes the context as it closes the panel waits for the
next open. Open-list checks run after render
and recheck the session and live context before acting. Retained content keeps the context of
its displayed rows separately from the request being made.

A context change reloads the list: it resets the source, restarts at the first page, and
increments the reload nonce so an already-settled answer cannot be reused. It also resets result
announcement deduplication and the non-typeahead roving seed. It preserves pending `update()`
authority and unavailable held-value fallbacks. Explicit `control.reload()` performs the same
list reload and additionally evicts unavailable fallbacks so their resolution is retried;
successfully resolved held records stay cached.

While a server query or context reload is pending, keyboard activation is held, including the
debounce window and the skeleton before any row is mounted. Each Enter press politely announces
“Still loading…” and selects nothing; press Enter again after results arrive. Activation is not
queued. Revealing another page leaves activation available, and local sources are unaffected.
Below `@minChars`, the keep-typing hint takes precedence over the loading announcement.

## Architecture

The three public modules (`d-select.gts`, `d-select-list.gts` and `select-engine.ts`) are facades
over collaborators in `-internals/`. Consumers never import from `-internals/`; unit tests of a
collaborator may.

The engine holds what a select is and decides: its value and the rules for changing it, its
options, how held values resolve, its texts and its extensions. It never touches the DOM, focus,
timers or services, so recipes, extensions and unit tests can drive it without rendering. The
coordinators turn it into a control on the page: open and close, focus, ARIA roles,
announcements, which rows are mounted, and loading feedback. Most of what sets the two
components apart lives there, which is why each has its own presenter and interaction
coordinator.

`SelectHost` joins the two. It builds the engine and passes it hooks (`onChange`, `requestClose`
and the announcer's callbacks), so the engine can report a change or ask to close without knowing
about a menu or a screen reader. Coordinators read engine state and call its methods. A change
that needs the DOM, focus or timing belongs in a coordinator; a rule that holds with no screen at
all belongs in the engine.

### Layout

`-internals/` has one folder per layer: `engine/`, `coordinators/` and `parts/`. A file directly in
a layer folder is shared by both components. A `d-select/` or `d-select-list/` subfolder holds
what only that component uses.

```
-internals/
  engine/
  coordinators/
    d-select/
    d-select-list/
  parts/
    d-select/
```

Tests follow the same layout: `tests/unit/ui-kit/select/{engine,coordinators}/` and
`tests/integration/ui-kit/select/{d-select,d-select-list,recipes}/`.

- `engine/`: the headless layer behind `SelectEngine`. The engine stays the single stable
  identity, because extensions key on its instance.
  - `select-sources.ts`: reactive state, and the paged source with one `PagedQuery` per query.
  - `select-args.ts`: the call-site arguments read live, the keys read once, and defaults that
    depend on several arguments.
  - `list-composer.ts`: the ordered `buildRows` compiler and row stamping.
  - `row-keys.ts`: the keys of the rows the engine builds itself.
  - `select-option.ts`: `selectOption` and the option class.
  - `resolved-option.ts`: the resolved option blocks receive for each value.
  - `value-resolver.ts`: value-to-record resolution and its caches.
  - `selection-updates.ts`: who may write during `control.update`.
  - `extensions.ts`: the `d-select-extensions` tiers and their steps.
  - `select-texts.ts`: text layers, defaults and validation.
  - `engine-control.ts`: the control a recipe or extension receives.
  - `types.ts`: the engine's public types, including the config a select resolves.
  - `legacy-select-kit-notice.ts`: reports `api.modifySelectKit` callbacks that targeted a
    replaced select-kit component, which no longer run. Removed at cleanup.

  The selection operations, limits and the order of change events live on `SelectEngine` itself.
- `coordinators/`: component-side classes that render nothing. Each is built once and
  configured with the component's `args` and callbacks; none holds the component.
  - `select-host.ts`: builds the engine and the helpers below, and forwards changes.
  - `select-presenter-base.ts`: shared presentation and the options presenter contract.
  - `select-announcer.ts`: which screen-reader announcement wins.
  - `windowed-list-coordinator.ts`: windowing, kept-mounted and sticky rows, jumps.
  - `load-feedback.ts`: loading timers and skeleton sizing.
  - `field-keyboard.ts`: keys in the query input that move between the field and its chips.
  - `interaction-modality.ts`: whether the last interaction was a key, a pointer or assistive
    technology.
  - `d-select/presenter.ts` (`DSelectPresenter`): `DSelect`'s variant and ARIA policy.
  - `d-select/interaction.ts` (`DSelectInteraction`): `DSelect`'s open and close, focus and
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
  - `keep-above-keyboard.ts`: the iOS keyboard correction.
  - `measure-placeholder.ts`: keeps a long placeholder whole beside chips.
  - `described-by.ts`: joins description ids into one `aria-describedby` value.
  - `d-select/single-trigger-display.gts`: what a single `DSelect`'s trigger shows.

### Why the panel is portaled

The overlay is a `DMenu`, so on desktop float-kit teleports the panel into a portal outlet near
the document root rather than rendering it beside the trigger. That is deliberate and worth not
undoing: the portal is what lets the panel escape the `overflow` clipping and stacking context of
whatever contains the field, and a combobox has to work inside modals, the composer, the sidebar,
admin tables and chat. A list rendered inline needs per-call-site fixes for every container that
clips it.

Inside a modal dialog the panel renders in the dialog's own outlet instead (`DModal` provides
one, marked `data-float-outlet`). Screen readers often ignore everything outside an open `aria-modal`
dialog, so a panel in the page's portal could be silent.

Rendering near the trigger (float-kit's `portalOutletElement`) was evaluated and rejected. It
would make the tab order correct for free, since the panel would be adjacent in document order,
but it re-acquires exactly that clipping tax. The cost is paid instead by `@inlineTabOrder`, which
makes the portaled panel take part in the tab sequence as if it were inline: Tab leads into the
panel's own controls and, off the end of them, continues from the trigger.

Two things to know when testing this area. float-kit renders floats **in place** under tests
(`DFloatPortal`, `@inline ?? isTesting()`), so a component test sees no portal. A float-kit test that renders
`DMenu` directly can force one with `@inline={{false}}` plus an outlet (see
`tab-order-inline-test.gjs`); `tab()` dispatches a cancelable keydown, so that does exercise the
real handling. What no component test can reach is a
browser adopting a scroll container as a tab stop: such an element reports `tabIndex === -1` and
matches no focusable selector, so `tab()` skips it whether or not it was suppressed. That one
assertion needs a real browser.

## Texts

Every text a select or a recipe draws or speaks can be set by the call site and overridden by an
extension: names, placeholders, panel messages, announcements, button labels and counts.
A record's data (names, titles) and an option's `description` setting are not texts.

### Setting a text

`@texts` takes a hash. Each entry merges over the layers below it, so overriding one text keeps
every other:

```gjs
<DSelect @options={{fruits}} @texts={{hash ariaLabel="Fruit" noResults="No fruit matches"}} />
```

Every text accepts the same three forms:

- **A translated string**, used as given. In a template, a fixed text is
  `(i18n "my_theme.fruit_empty")`.
- **A translation key**, `(hash translationKey="my_theme.results")` in a template or
  `{ translationKey }` in JavaScript. The engine fills the message with the text's values, so
  plurals and word order stay right. Use it for a text the engine passes values to; a fixed text
  reads better with `i18n`. A plain string that is itself a translation key warns in development,
  because a `DButton @label` habit would show the key.
- **A function** `(values, context) => string`. It returns `""` for no text, or `null` or
  `undefined` to hand back to the layer below. A text that needs a value the engine doesn't pass
  uses a function that closes over its own state; there is no `{ translationKey, values }` form.

The values are named after the default translation's placeholders (`item`, `label`, `value`,
`count`, `added`, `not_added`, `results`, `query`, `selected`), and `count` is always a number. Extra values are harmless, since a
message fills only the placeholders it has. The context holds `kind`, `identifier`, `multiple`
and `text(key, values)`, which renders another text. For the text being evaluated, `text` returns
the layer below, so a function can decorate the default or hand back to it.

### No text

`""` means "no text", at any layer, and the engine then leaves the place out: a drawn text isn't
rendered, an attribute (`placeholder`, `aria-label`, `aria-describedby`) is omitted, and an
announcement is skipped. Nullish means "not set at this layer". Two exceptions:

- `noResults: ""` drops the text, but keeps the element that records the result count.
- **Required texts** name a control or a group, so they can't be empty: `ariaLabel`, `clear`,
  `clearAll`, `retry`, `removeSelected`, `chipsLabel`, `stripLabel`, `footerLabel`, `labelWithValue`,
  `labelWithCount`, `unresolvedValue`, `createOption`, `removeHint`, `lockedHint` and `loadError`, plus
  `noneLabel` and `loadingLabel` while their switch is on. An empty one asserts in development
  and falls back one layer in production. `ariaLabel` isn't checked under `@ariaLabelledBy`.

A computed value that is `""` when unset needs `|| undefined` to keep the default.

### Layers

From lowest to highest, per entry:

1. the engine's default (`DEFAULT_SELECT_TEXTS`);
2. the recipe's `@kindTexts`, one object or a list of layers, lowest first (see below);
3. the call site's `@texts`;
4. the `texts` key of `config` extensions: `forAll`, then `forKind`, then `forIdentifier`,
   each in registration order (`spec.config(() => ({ texts: { noResults: "…" } }))`).

A recipe built on another can pass `@kindTexts` as a list, inner recipe first. Each layer stays
separate, so a function in the outer layer can build on the inner one: `context.text(ownKey)`
reads the inner entry for the same key, and returning `null` or `undefined` hands the key back
to it. A spread (`{ ...INNER_TEXTS, placeholder: … }`) replaces the inner entry, so both of those
reach the engine's default instead. When every outer entry simply replaces the inner one, as in
the tag recipes, a spread is simpler and renders the same.

```js
kindTexts = [
  INNER_TEXTS,
  { placeholder: (values, context) => `${context.text("placeholder")} ${i18n("my_theme.optional_suffix")}` },
];
```

An extension's callback reads the merged entries so far as `current.texts`. A recipe's
`@kindTextWrappers` get the final say over a key, after every layer (see
[Tag recipes](#tag-recipes)). A function that throws or returns another type, or two texts that
read each other, assert in development and fall back one layer in production.

`@noneOption` and `@loadingStatus` are switches, also core config keys. They turn on the none
option and the loading status line, and `noneLabel` and `loadingLabel` word them, so a `forAll`
rewording never turns a feature on.

A recipe reads its texts with `renderSelectText(config, key, values)`, from the `config` that
`@extraOptions`, the group builders and the blocks receive. `renderSelectText` is exported
from `select-engine.ts`, with the `SelectText`, `SelectTexts`, `SelectTextContext` and
`SelectTextWrapper` types. The engine reads its own texts with its `text(key, values)` method.

### Development checks

In TypeScript, each component's `@texts` accepts only its own keys (the engine's on DSelect and
DSelectList, plus the recipe's on a recipe), so a misspelled key in a `(hash …)` fails type
checking. `SelectTexts<K>` takes the allowed keys, and `SelectCoreTexts` is the engine's set.

Asserts: an unknown key in `@texts`, `forKind` or `forIdentifier`, a wrong entry type, a string
containing `%{`, a failing function or a cycle, an empty required text, `@kindTexts` without
`@kind`, and a recipe key that matches an engine key except for case. In `forAll`, a key that
differs from a known text only in case asserts; any other unknown key warns once overall, because
it may belong to a kind that isn't on the page. The keys reserved for recipes are ignored without
a warning. Warnings, once per key per select: a `{ translationKey }`
missing from the locale, and a plain string that is a translation key. Production drops an
unknown key silently.

### Engine texts

| Key | Default | Values | Where |
|---|---|---|---|
| `ariaLabel` | `d_select.aria_label` "Options" | | Names the trigger, the list and the panel. Required |
| `caption` | none | | Drawn at the start of the trigger, and names the control in place of `ariaLabel`. See [Captions](#captions) |
| `labelWithValue` | `d_select.label_with_value` | `label`, `value` | Name of a button trigger, or a disabled static one, while a value is held. A focusable static combobox exposes its value itself. Required |
| `labelWithCount` | `d_select.label_with_count` | `label`, `count` | Compact multi trigger name. Required |
| `placeholder` | `d_select.placeholder` "Select…", or `d_select.add_placeholder` "Add…" when multiple | | Trigger and input with nothing held, unless a none option shows instead |
| `addMorePlaceholder` | `d_select.add_placeholder` "Add…" | `selected`, `minimum`, `maximum` | Multi-select input after the chips, while another value can be added |
| `searchPlaceholder` | `d_select.search_placeholder` "Search…" | | Panel and modal search field |
| `noResults` | `d_select.no_results_for` "No results for “…”" while a query is typed, or `d_select.no_results` "No results found" | `query` | Empty state, drawn and announced |
| `minChars` | `d_select.min_chars` | `count` | Drawn and announced below `@minChars` |
| `maximum` | `d_select.maximum` | `count` | Limit line at `@maximum`, announced |
| `minimum` | `d_select.minimum` | `count`, `selected` | Limit line below `@minimum`, announced |
| `maxLoaded` | `d_select.max_loaded` | | Hint at `@maxLoaded`, announced |
| `noneLabel` | `d_select.none_label` "None" | | The none option, with `@noneOption`, and the field's value while nothing is chosen |
| `loadingLabel` | `d_select.loading_label` "Loading…" | | Loading status, with `@loadingStatus` |
| `loadError` | `d_select.load_error` | | Error box. Required |
| `retry` | `d_select.retry` | | Retry button. Required |
| `unresolvedValue` | `d_select.unresolved_value` | `value` | A held id no source resolved. Required |
| `createOption` | `d_select.create_option` "Add “…”" | `label` | The create option. Required |
| `typeHint` | With `@allowCreate`, `d_select.search_or_add` "Search or add a new one", or `d_select.type_to_add` "Type to add a new one" in an empty list; otherwise none | `creates`, `listed` | What typing is for, while nothing is typed: above the options (`listed` is true), or in an empty list in place of `noResults`. It is outside the listbox, which admits only options, and is announced once per opening. Not shown at `@maximum`, below `@minChars`, once `@maxLoaded` is reached or with the `static` variant |
| `clear` / `clearAll` | `d_select.clear` / `d_select.clear_all` | | Clear control, single / multiple. Required |
| `chipsLabel` / `stripLabel` | `d_select.chips_label` / `d_select.strip_label` | | Chip list / selection strip. Required |
| `removeSelected` | `d_select.remove_selected` | `item` | Touch remove buttons. Required |
| `removeHint` | `d_select.remove_hint` | | Chip and strip remove hint. Required |
| `lockedHint` | `d_select.locked_hint` | `item` | Hint on a chip, strip item or option that can't be removed. Required |
| `chipsHint` / `selectedOptionsHint` | `d_select.chips_hint` (`d_select.chips_hint_rtl` on a right-to-left page) / `d_select.selected_options_hint` | `rtl` | Input description beside chips |
| `selectedCount` | `d_select.selected_count` | `count` | Compact count description |
| `compactCount` / `moreChips` | `d_select.compact_count` / `d_select.more_chips` | `count` | Count with `@maxVisibleChips=0` / overflow badge |
| `footerLabel` | `d_select.footer_label` | | Panel footer group. Required |
| `optionSelected`, `optionAdded`, `optionRemoved` | `d_select.option_selected`, `option_added`, `option_removed` | `item` | Announced |
| `optionsAdded`, `optionsNotAddedHeld`, `optionsNotAddedLimit` | `d_select.options_added`, `options_not_added_held`, `options_not_added_limit` | `count` | Announced bulk parts |
| `optionsRemoved` | `d_select.options_removed` | `count` | Announced when a clear that keeps locked values removes several |
| `bulkAddSummary` | `d_select.bulk_add_summary` | `added`, `not_added` | Announced, joins the parts |
| `allAlreadySelected` | `d_select.all_already_selected` | | Announced when a bulk add adds nothing |
| `selectionCleared`, `updatingSelection` | `d_select.selection_cleared`, `updating_selection` | | Announced |
| `resultsCount`, `resultsLoaded` | `d_select.results_count`, `results_loaded` | `count` | Announced |
| `filteredResults` / `filteredResultsAll` | `d_select.filtered_results` / `filtered_results_all` | `results`, `query`, `selected` / `results`, `selected` | Announced count, with its query and how many are selected |
| `selectedOfResults` / `noneOfResultsSelected` | `d_select.selected_of_results` / `none_of_results_selected` | `count` / none | The "selected" part of that count |
| `stillLoading`, `loadingMore`, `loadingComplete` | `d_select.still_loading`, `loading_more`, `loading_complete` | | Announced |

`maximum` is left out of `addMorePlaceholder`'s values when the select is uncapped. The engine
draws `addMorePlaceholder` only on a field that has an input (the desktop trigger and the mobile
typeahead modal), and never at `@maximum` or while disabled or pending. When the input
also has a description, the engine repeats its placeholder as a hidden first description, because
VoiceOver with Chrome drops the placeholder otherwise.

`DSelectList` takes `@texts` too; it draws the search, list and announcement texts.

### Recipe texts

A recipe declares the same keys on every select, whatever `@multiple` is, and sets defaults for
engine keys through `@kindTexts`.

| Recipe | Key | Default | Values |
|---|---|---|---|
| `DSelectCategory` | `ariaLabel` | `categories.category`, or `categories.categories` when multiple without `@maximum={{1}}` | |
| | `placeholder` | single: Uncategorized's name when it is offered, otherwise `category.choose`; multiple: the engine's | |
| | `readOnlyDescription` | `category_row.read_only_description` | |
| | `familyFooter` | `category.select_with_subcategories_count`, or `category.select_with_subcategories` with no count | `category`, `count` |
| `DSelectCategoryFilter` | `ariaLabel` | `categories.filter_by_categories_label` / `filter_by_subcategories_label` | |
| | `placeholder` | `categories.categories_label` / `subcategories_label` | |
| | `removeFilter`, `noSubcategories` | `categories.remove_filter`, `categories.no_subcategories` | |
| `DSelectTag` | `ariaLabel` | `tagging.tag` while it holds at most one, otherwise `tagging.tags` | |
| | `placeholder` | the engine's; fields that set a topic's tags pass `tagging.choose_for_topic` | |
| | `addMorePlaceholder` | the `addMoreTags` text | `selected`, `minimum`, `maximum` |
| | `addMoreTags` | `tagging.add_more_tags` | |
| | `minimum`, `maximum` | `tagging.required_tags_progress`, `tagging.max_tags_reached` | as the engine's |
| | `requiredTagGroup`, `requiredTagGroupRemaining` | `tagging.choose_for_topic_required_group`, `tagging.choose_more_required_group` | `count`, `name` |
| | `minimumPlaceholder`, `minimumRemaining` | `tagging.choose_for_topic_required`, `tagging.choose_more_required` | `count` |
| | `tagCountBadge`, `tagCount` | `tagging.tag_count_badge` (drawn), `tagging.tag_count_hidden` (spoken) | `count` |
| `DSelectTagFilter` | `ariaLabel`, `placeholder` | `tagging.filter_by_tags_label`, `tagging.selector_tags` | |
| | `removeFilter`, `noTags` | `tagging.selector_remove_filter`, `tagging.selector_no_tags` | |
| | `maxLoaded` | `tagging.filter_to_narrow_tags`, below the first `max_tags_in_filter_list` top tags | |
| `DSelectTagGroup` | `ariaLabel` | `tagging.tag_group_label` while it holds at most one, otherwise `tagging.tag_groups_label` | |
| | `placeholder` | the engine's; the category's allowed tag groups field passes `category.tag_groups_placeholder` | |
| `DSelectTopic`, `DSelectTopicList` | `ariaLabel` | `select_topic.topic` while it holds at most one, otherwise `select_topic.topics`; `select_topic.message` / `messages` for messages | |
| | `placeholder` (`DSelectTopic`), `searchPlaceholder` | `select_topic.search_placeholder`, or `select_topic.message_search_placeholder` for messages | |
| | `unresolved` | `select_topic.unresolved` | `id` |
| `DSelectLocale` | `ariaLabel` | `select_locale.language` while it holds at most one, otherwise `select_locale.languages` | |
| `DSelectPermission` | `ariaLabel` | `select_permission.permission`; a row of grantees passes `access_control.manage.grantee_permission` | |
| | `removeLabel`, `removeDescription` | `access_control.manage.access_permission_remove`, `access_control.manage.access_permission_remove_description` | |

`DSelectTagFilter` also takes `DSelectTag`'s keys, under its own. The tag picker's placeholder
wrappers are described under [Tag recipes](#tag-recipes).

## Custom option content

Named blocks control what the component renders: `:option`, `:selection`, `:selectionLoading`,
`:unresolved`, `:groupHeader`, `:groupFooter`, `:skeleton`, `:empty`, `:listHeader`,
`:footer` and `:error`.

**Supply a block only when an argument cannot express the content.** `@labelField` picks the
field to display, `@iconField` (or an option's `icon` setting) draws a glyph before each option
and held value, `@selectedIcon` changes the mark beside the chosen option, `@icon` puts a glyph in the trigger,
and `@texts` rewords the empty state (`noResults`). The select draws an option's icon before the
content of `:option` and `:selection`, so those blocks never draw it again. A `:groupHeader` or
`:groupFooter` that draws an action row draws its own icon. A block that reproduces one of those is not
neutral: it costs behaviour (see `:selection` below) and it costs the reader a reason to look.

### What each block replaces

Every block lands **inside** markup the component keeps, so you supply content, not structure:
the option's `role`, its selected and disabled state, its ARIA position, the group header's
label id, the empty state's announcement and the error state's `role="alert"` are all still
handled for you.

`:error` is yielded a `retry` action alongside the error, so a block that wants its own recovery control
can render one; the component's retry is shown only when no block is supplied.

`:empty` is yielded the same live state as `:listHeader` and `:footer`, so its message can depend
on what was searched. Read `state.query`, the search the empty result is for, rather than
`state.filter`, which can already hold a newer keystroke. The empty state announces the block's
rendered text in place of the `noResults` text, read when the announcement fires, so what is
spoken matches what is drawn.

`:option`, `:selection`, `:unresolved`, `:groupHeader`, `:groupFooter`, `:empty`, `:listHeader`
and `:footer` also yield the select's resolved config, so a recipe can render values extensions
override (see [Recipes](#recipes)). It comes after the block's own values, and for the group
blocks before the group.

A block that draws a picture before the name, such as an image the select can't draw as an icon,
wraps it in `d-select__glyph`. Icons and images inside it share one size,
`--d-select-glyph-size` (`1em` by default), so a list mixing them lines up, and a described row
starts its description under the name rather than under the picture.

`:option`, `:selection` and `:unresolved` yield `(option, config)`. The option is the resolved
option: what the select made of every source that knows the value, the one the row, the chip and
the trigger draw. Read what the select shows from it (`option.label`, `option.icon`,
`option.description`) and the caller's data from `option.record`. A block that draws
`option.record.name` instead of `option.label` ignores a `label` setting and `@labelField`. When
a block reads several record fields, name the record once:

```gjs
<:option as |option|>
  {{#let option.record as |person|}}
    {{option.label}}
    <span class="meta">{{person.title}} · @{{person.username}}</span>
  {{/let}}
</:option>
```

`:groupHeader` and `:groupFooter` draw every header and footer, text or action, and `:option`
never receives one. They yield `(option, config, group)`. A text header's or footer's option
carries the builder's text as its `label`; an action header's or footer's option is the
builder's option, resolved. `group.key` is the group's key, and `option.action` tells an action
header or footer from a text one, so one block can draw group-specific content for either kind.

`:option` draws every other option, including the create option and action options such as a
recipe's shortcuts, so a block must handle both. `option.create` marks the create option, which
should name what it creates, as the `createOption` text does, and `option.action` holds an action
option's handler. A recipe forwards both parameters, so a caller's block can tell the options
apart without knowing the recipe's record fields.

```gjs
<:option as |option config|>
  {{#if option.create}}
    {{renderSelectText config "createOption" (hash label=option.label)}}
  {{else}}
    {{option.label}}
  {{/if}}
</:option>
```

`@groupHeader` (the builder) and `<:groupHeader>` (the block) share a name across separate
namespaces, and `<:groupFooter>` is unrelated to the panel's `<:footer>`.

### Blocks that interact

- **`:footer` outlives the list.** It is a sibling of the async content rather than part of it,
  so it renders in every panel state: while loading, when populated, when empty, and when the
  source has failed. Gate its contents on the yielded `total`/`loadedCount` rather than assuming
  there are options, or a footer will read "12 results" underneath "Nothing matches".
- **A `:groupHeader` or `:groupFooter` does not replace the option description.** Each option is
  `aria-describedby` a dedicated label span holding the builder's text for its group's text
  header, then its text footer; arbitrary custom markup, counts, and hints remain visible in the
  option without being repeated for every option. Keep a text footer short and about the group, since
  it is what repeats, and never end it with a bare number, which runs into the spoken position.
- **A group block never names an action option.** For an action header or footer, the label of
  the builder's record (through `@labelField`) is the option's spoken name and the block's drawing is hidden
  from screen readers. So the label must contain the words the drawing shows (WCAG 2.5.3, label
  in name), and counts or hints in the drawing must not carry meaning the label lacks.

### Accessibility rules for block content

- Icons rendered through the icon helper are `aria-hidden` by default. Do not give one an
  `aria-label` in an option whose text already names it.
- Avatars and other decorative images need an empty `alt`, or the option's name is doubled.
- In an interactive multi-select chip, the accessible name is built from what `:selection`
  renders (the label span is hidden and pulled back in by the remove button). Display-only
  chips expose the label directly. An icon-only or image-only chip is
  announced as a bare remove button.
- Never render a trailing bare number; it is announced as part of the option's name ("performance
  871"). Use a phrase, or hide the visual figure and supply one.
- No interactive content in `:option`, `:groupHeader` or `:groupFooter`. In a text header or
  footer (`role="presentation"`) it cannot be reached from the keyboard; inside an option it is
  flattened into the name, and a click on it reaches the option's handler, so it runs the
  option's action. An action belongs in an action option returned by `@groupHeader` or
  `@groupFooter`.
- **Naming the control:** use the `ariaLabel` text, the `caption` text (drawn in the trigger, see
  [Captions](#captions)), or `@ariaLabelledBy` with the id of a caption already on the page.
  `ariaLabel` and `@ariaLabelledBy` are not drawn. `@ariaLabelledBy` names the trigger, its query
  input, the list and the panel, including the mobile modal. The trigger reads the held value, or
  a compact select's count, after the caption. An enabled static trigger already shows its value as
  text, so it adds nothing. An id missing from the page warns in development. A wrapping `<label>`
  does not name the control, so one of the three above is still needed. Clicking it focuses the
  field without opening the panel: the trigger's first labelable element is a hidden input that
  takes the click, so it never reaches a chip's remove control or the clear control.
- `:selection` is the only block whose mere presence changes behaviour. On a desktop typeahead it
  moves the label out of the input into a sibling element until the field is focused; the input's
  value is empty at rest, and the control advertises the selection through `aria-describedby`
  instead.

Worked examples of every point above live on the styleguide's select page, under Row content.

## Extension points

Plugins and themes customize selects through one value transformer, `d-select-extensions`.
Its value is a registry, and each registration targets selects explicitly:

- `forAll(setup)` reaches every select.
- `forKind(kind, setup)` reaches selects whose `@kind` matches. A kind names what a select is,
  such as `"select-tag"`. Recipes set it.
- `forIdentifier(identifier, setup)` reaches selects whose `@identifier` matches. An identifier
  names one call site, such as `"composer-tags"`.

Names match exactly, and there is no inheritance or fan-out. A select has at most one kind and
one identifier, both fixed when it is created. `@identifier` is also the menu's identifier, so
selects that share one cannot be open together, and an identifier equal to another menu's closes
that menu when the select opens. Name kinds after the component and identifiers as
`<surface>-<role>`. Until cleanup, `@legacyKind` carries the replaced select-kit name(s) for the
`modifySelectKit` deprecation only; it is never rendered and does not match `forKind`.

Each recipe's root carries its own block class, named after the recipe: `d-select-category`,
`d-select-tag`, `d-select-tag-filter`, `d-select-user` and so on. Style a recipe through that
block, and a single place through a class the call site adds. The old select-kit names
(`.category-chooser`, `.mini-tag-chooser`, `.tag-drop`) are never on the new controls.

```js
import { trackedObject } from "@ember/reactive/collections";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

api.registerValueTransformer("d-select-extensions", ({ value: selects }) => {
  selects.forKind("select-tag", (spec) => {
    // One state object per select: setup runs once for each matching select.
    const state = trackedObject({ suggesting: false });

    spec.content((options, { filter }) => {
      if (filter) {
        return options;
      }
      const toggle = selectOption(
        {
          id: "suggestion-mode",
          name: i18n(state.suggesting ? "back" : "suggest"),
        },
        {
          onSelect(control) {
            state.suggesting = !state.suggesting;
            control.reload({ immediate: true });
          },
        }
      );
      return [toggle, ...options];
    });

    spec.load((load, { filter }) => {
      if (filter) {
        state.suggesting = false;
      }
      return state.suggesting ? loadSuggestions : load;
    });
  });

  selects.forIdentifier("composer-tags", (spec) =>
    spec.config((current, { instanceContext }) => ({
      disabled: instanceContext.locked,
    }))
  );
});
```

In this example `loadSuggestions` follows the same contract as `@load`, and the translation keys
name the Suggest and Back options.

### Setup

- A matching setup runs once per select, when the select is created, as
  `setup(spec, { kind, identifier })`. Variables it declares belong to that select.
- Setups run from general to specific: `forAll`, then `forKind`, then `forIdentifier`, each in
  registration order. A call-site extension therefore overrides a kind-wide one.
- Setup only declares. It is synchronous and gets no control and no context data. A setup that
  throws or returns a promise is reported and skipped as a whole.
- The registry and each `spec` are sealed once setup ends, so a stored one throws when called
  later. Reading an unknown `spec` member throws.
- Register at boot, before any select is created. A select never sees a registration made after
  it was created.

### The points

Each method on `spec` appends a callback. Callbacks for the same point compose in setup order.

| Method | Runs | Callback |
|---|---|---|
| `content(fn)` | when the list is built | `(options, ctx) => options`. Returns the next list. |
| `optionAttributes(fn)` | for each option | `(attributes, ctx) => void`. Mutates `attributes.classes` and `attributes.title`. |
| `config(fn)` | when presentation is read | `(current, ctx) => partial`. Returns overrides; a key set to `undefined` keeps its value. |
| `load(fn)` | once per query, `@load` selects only | `(load, ctx) => load`. Must return a function. |
| `change(fn)` | on each selection change | `(next, ctx)`. Call `next()` before returning to continue. |

**`content`** gets options and returns the next list. Read a record through `option.record`, and
change what an option does with `option.with(settings)`, where `undefined` keeps a setting and
`null` clears it. A returned record becomes an option with no settings: nothing is carried over
from an input with the same value, and fields on the record (`disabled`, `description`,
`onSelect`, `sticky`) are data, never settings. Give an option `position: "sticky"` to keep an
action such as "Suggest" visible at the top while the list scrolls (see [Position](#position)). A result that is not
an array is a development assertion and otherwise leaves the list unchanged. Content changes are reflected in
`aria-setsize` and the announced count. On paged sources, the set is the declared total plus the
extensions' net change. Two reveals in a row that add no visible options stop paging for that
query. The set is then sized by the options shown, and the footer's `total` becomes undefined.
Otherwise, footer `total` and `loadedCount` remain source counts. A group's action header or
footer is an option too, so `aria-setsize` counts every one shown: with a declared total it grows
as pages add groups (40 + 2, then 40 + 5), and a reveal that only adds a footer announces one more
result. Paging never counts them.

**`optionAttributes`** gets a fresh `{ classes: [], title: undefined }` for each option and adds
them to the option's element; it cannot change what the option is or does. Classes are added
after the core classes, and falsy entries are ignored. `title` renders only when a callback sets
it; a record's own `title` field is never a tooltip. It runs for the none, create and action
options, but not for text group headers and footers, dividers, chips or the trigger. A group's
action header or footer is an option, so it runs for those. The context adds `option`
(with its settings), `record`, `selected` and `disabled` (which includes selection-cap
restrictions). It has no `control`. An option rebuilt with equal settings does not run the step
again.

**`config`** overrides presentation. The core keys are `caretIcon` (a string or
`{ open, closed }`), `iconOnly`, `searchIcon`, `icon`, `showCaret`, `clearMode`, `noneOption`,
`ariaRequired`, `loadingStatus`, `disabled` and `texts` (see [Texts](#texts)), plus the keys a recipe declares
(see [Recipes](#recipes)). `current` holds the values so far, starting from the call site's
arguments. Every key is last-wins except `disabled`, which can add a lock but never lift one, and
`texts`, which merges per entry. `iconOnly` needs an `icon` and an `ariaLabel` text above the
engine's default: without either it is ignored with a warning. A `clearMode` that loosens
`"never"`, or a `noneOption`, on a single select whose `clearMode` is `"never"` asserts in
development, because either would empty a value that must stay; a `forAll` step that sets them
leaves those selects alone by returning nothing when `current.clearMode` is `"never"`. A key that is neither core nor declared
warns in development and is ignored, and a non-object result is skipped. The values resolve once
per change in what they read, not once per option. The context has `value` and `control`, and no
`config`, because config cannot depend on itself.

**`load`** receives the loader for a new query and returns the one to use. The loader it receives
answers with options, so a step reads the settings the steps inside it gave; a record it returns
becomes an option with no settings. Remote work an
extension adds belongs here rather than in an option's `onSelect`: a pending loader shows the
loading skeleton (with `loadingStatus` on, `loadingLabel` captions it, with a spinner, in place of one skeleton row), its
`signal` cancels a superseded request, and a rejection shows the error state. It runs when the
query's first page starts, outside render, and the returned loader handles every reveal of that
query. Its context includes `loadContext`, the query's snapshot of `@loadContext`. A filter
change starts a new query. A mode flip without a filter change needs a changed `@loadContext`
entry or `control.reload()`; otherwise it applies at the next query.

**`change`** wraps the controlled `@onChange`. Call `next()` before returning to let the change
through; not calling it vetoes the change. A `next()` called after the middleware returned does
nothing and warns in development, and a second call does nothing. To confirm a change first, do
it at the call site's `@onChange`. The context adds `value` and `records`, the change being made,
and `control`.

### Contexts

Every callback gets `kind` and `identifier`, the select's names (`undefined` when absent), and two
namespaces of outside data, so a key core adds later never collides with one an extension
relies on:

- `kindContext` comes from `@kindContext`, the recipe's raw state, such as its scope.
- `instanceContext` comes from `@instanceContext`, which a call site sets, such as the topic
  being edited. A recipe forwards the one it was given.

Both default to a frozen empty object, so `context.kindContext.scope` is always safe to read.
Derived values such as labels are recipe config, not `kindContext`.

`content`, `optionAttributes`, `load` and `change` contexts also carry `config`, a frozen snapshot of the
resolved core and recipe values.

`content`, `optionAttributes` and `config` run while the list renders, so they must be pure. They must not
write tracked state or call `update()` or any control or scope verbs. Those are for event time,
such as an option's `onSelect`. A callback that reads tracked state runs again when that state
changes. `load` runs outside render and may update its own state, such as leaving a mode when the
query has a filter. Read `control.pending` in `content` to return a reactive loading option:

```js
selectOption(
  { id: "suggest", name: control.pending ? i18n("suggesting") : i18n("suggest") },
  { disabled: control.pending, onSelect: suggest }
);
```

### Errors

Every setup and callback runs through the transformer error handling: a failure is reported and
rethrown in tests. In production a failing setup is skipped, `content` and `load` keep the
previous value, `optionAttributes` keeps what was already set, `config` skips that result, and a failing
`change` middleware falls through to `next()` unless it already called it. An error thrown by the
consumer's `@onChange` is never treated as a broken extension: it reaches the caller.

### The control

`control` is the select's handle. Action options receive it as `onSelect(control, record)`, and
the `content`, `config`, `load` and `change` contexts carry it. Each control is frozen and lives
as long as the select. Content that runs for the held values gets a separate control whose
`filter` is always empty. It exposes:

- `value`, `filter`, and tracked `pending` (whether async update work is in flight).
- `close()` to close the overlay.
- `select(entry)` to set a single value or add a multi value. The entry is a record or an
  option, and the select honours exactly what it is given: a bare record is an option with no
  settings, a disabled option selects nothing, and an action option asserts.
- `selectMany(entries)` to add a batch with one `change` middleware run and one `@onChange`.
  It skips disabled and action options, already-held and duplicate values, and truncates to
  the remaining `@maximum` capacity. It caches added records for display. Empty and locked
  batches emit nothing; even an all-held or fully capped batch supersedes older update work.
  A batch that adds nothing because its entries were held or over the limit emits no change,
  but is announced ("All already selected", or the skipped count with its reason), pastes
  included.
  On a single-select it selects the first new eligible entry.
- `deselect(entry)` to remove a multi value, or clear a single value only if that record is
  held. A locked value stays.
- `clear()` to clear a nonempty selection, keeping its locked values.
- `reload()` to start a new query, even with the same filter. It does not supersede a pending
  `update()`. Its loading state waits out the usual delay, so a fast answer never flashes a
  skeleton. `reload({ immediate: true })` shows it at once, for a reload that switches what the
  list shows (a toggle into or out of suggestions), where the options on screen are already
  wrong. A loader that can answer synchronously (cached results) shows no loading state either
  way.
- `update(work)` to run synchronous or asynchronous work with a selection update scope.

The scope has an `AbortSignal` named `signal`, a pure `current` reader, and `select(entry)`,
`selectMany(entries)`, `deselect(entry)`, and `clear()` verbs. Pass `scope.signal` to cancellable
requests so the engine can stop them when the update is superseded or the select is destroyed.
The signal is live during synchronous and asynchronous work and aborts with an `AbortError`
reason. The update's own scope writes and `control.reload()` do not abort it.
It has no `close()`, `reload()`, or `update()`. Inside `work`, call the scope's selection verbs.
Calling `control.select()`, `control.selectMany()`, `control.deselect()`, or `control.clear()` expresses external
selection intent and supersedes your own update. Scope writes use the normal selection rules,
including caps, `change` extensions, resolved-record caching, `@onChange`, and close-on-select;
they do nothing while locked or after the scope loses authority.

```js
onSelect: (control) => {
  const filter = control.filter;
  control.update(async (scope) => {
    control.close();
    const record = await suggest(filter, { signal: scope.signal });
    if (record) scope.select(record);
    else if (scope.current) noSuggestionsToast();
  }).catch((error) => {
    if (error.name !== "AbortError") popupAjaxError(error);
  });
},
```

Read `control.filter` before the first `await`, so later typing does not change the request's
input. Check `scope.current` before reporting a no-change outcome, such as a toast. If closing
after an `await`, use `if (scope.current) control.close()` so stale work cannot dismiss a newer
interaction. `update()` rejects when work throws or rejects, so catch the returned promise.

A newer update, any external selection intent (including a re-pick, removal, or clear), opening
a closed panel, or destruction supersedes the scope and aborts its signal. Closing and filter
resets and reloads do not. A parent value change can make `scope.current` false; a reordered
multi value counts as a change. Reading `current` does not abort the signal, and the scope can
become current again if the parent value changes back. An attempted write while stale
supersedes the scope. Once work ends, its scope is no longer current.

While async work is pending, the trigger shows selection loading feedback and a spinner.
Synchronous work has no loading flash. Programmatic single sets and re-picks are announced;
multi adds and removals keep their per-value announcements, and clear announces "Selection cleared".
A batch announces one combined polite message: “3 added”, with “2 not added: already selected”
and/or “1 not added: over the limit” when applicable. Repeated batch entries count as already
selected. Disabled and action options are silently skipped. Bulk feedback replaces
single-value feedback and suppresses the trailing result count.
No-change and superseded work announce no outcome, so extensions should announce their own
no-change result alongside a toast. Control methods do nothing once the select is destroyed.

### Parsing pastes

`@parsePaste(text, context)` receives plain clipboard text and a snapshot of `{ filter,
config, value }`. It runs on the desktop and mobile typeahead query inputs and the button
variant's filter. Return `null` or `undefined` to leave native paste untouched (for example,
for a single token), or an array of records or options to prevent native paste and call
`selectMany`, which skips disabled and action options.
An accepted array clears the original query, including when the batch adds nothing. A
rejected promise changes nothing.

Without `@parsePaste`, a multi-select parses pastes itself: two or more
`|`-separated names are matched against the options the source knows (every `@options` entry,
or the options `@load` has returned so far), by value or by label ignoring case. A name that
matches a disabled or action option adds nothing. A name with no option is created where
`@allowCreate` allows it, and is skipped otherwise. A single name pastes as text.

```gjs
<DSelect
  @multiple={{true}}
  @onChange={{this.onChange}}
  @options={{this.options}}
  @parsePaste={{this.parsePaste}}
  @value={{this.value}}
/>
```

The parser may return a promise of an array or a nullish result. A promise prevents native
paste immediately and runs through `control.update()`, so a hand pick or newer selection
intent supersedes the parser. Parsing and batch middleware share one update scope, including
synchronous parsers. Query cleanup rechecks the scope after middleware and only clears the
same query in the same open session. Newer typing is preserved even if the batch still lands.
An asynchronous nullish result makes no selection change and leaves the query intact.

While a promise is pending, the open list shows its loading state, so no option can be picked
even if the user types; the typed text stays. The held chips stay drawn, followed by one
placeholder chip (`engine.pastePending`). Removing a chip, like any other selection change,
cancels the paste. Other asynchronous updates still draw every chip as a placeholder.

### Recipes

A recipe is a specialized `DSelect` for one kind of value, such as categories or tags. Recipes are
meant to live in `ui-kit/select/recipes/`. Recipes in this directory are the domain-specific
exception to the kit's domain-free primitives. A recipe:

- sets `@kind`, and passes `@kindContext` with its raw state;
- forwards the call site's `@identifier`, `@instanceContext`, `@selectedIcon` and `@onChange`, and
  its `:option`, `:selection` and `:footer` blocks. A recipe that can hold several values also
  forwards `@lockedValues`, in the keys its select holds (tag recipes take names). Its signature
  extends `SelectRecipeArgs` or `MultiSelectRecipeArgs` from `recipes/-internals/recipe-args.ts`,
  and the recipe test `recipe-args-test.gjs` checks that each of those arguments takes effect.
  The test lists every recipe and fails on one it doesn't list;
- roots in its own `d-select-<recipe>` block;
- takes `@legacyKind` only when its call sites replaced select-kit components, so old
  `modifySelectKit` callbacks are reported. It then sets the replaced kind as its default and
  declares the argument in its own signature. The test checks that every other recipe ignores it;
- forwards the arguments a FormKit select field passes to its recipe, listed in
  `FORM_FIELD_ARGS`: the id, the label and description ids, the required, invalid and disabled
  states, `@multiple`, `@noneOption` and `@clearMode`. A recipe that can't hold none, such as
  `DSelectPeriod` and `DSelectPermission`, leaves out the last two. The same test checks each one;
- owns its source, because its rules (exclusion, caps, held lookups) apply to every option it
  lists. A call site with its own data passes it under DSelect's name for that kind of source,
  `@options` for a local list or `@load` for a server, as the recipe's domain type (groups,
  tags), wrapped with `selectOption` where an entry needs settings, and only the kind the recipe
  uses. The recipe runs its rules on those records, lists them as they are wherever it can so
  `option.record` is what the caller passed, and documents which rules it leaves to the source.
  A recipe that must build its own record from a caller's carries the caller's settings over
  with `option.settings`. `DSelectGroup` and `DSelectTagFilter` take `@options`, `DSelectUser`
  takes `@load`. An extension changes the options through `spec.load` or `spec.content`;
- passes `@suppressFooter={{not (has-block "footer")}}` with a forwarded `:footer`. A forwarded
  block always counts as passed, so without it every recipe panel ends in an empty footer;
- never sets its own `@identifier`, which would take the call-site tier away from its callers.

#### What the engine already does

A recipe states its domain's rules and renders its options. Before writing anything else, check this
list; if a need is missing from it and from the domain's model, ask before adding code.

Sources (`-internals/engine/select-sources.ts`):

- `@options` is a client source, which the engine answers itself; `@load` is a server source
  (`PagedSource`), even when it answers synchronously.
- A `@load` that returns a plain array has returned the complete set. Return
  `{ options, total, hasMore, cursor }` only to page: the engine keeps the offset, the page number and
  the cursor, hands them back as `opts.offset`/`opts.page`/`opts.cursor`, and asks again on a
  reveal. A recipe never counts pages itself.
- `hasMore: false` always ends paging. `hasMore: true` asks for another page until the loaded
  options reach a declared `total`. Without `hasMore`, a `total` above the loaded count asks for
  another page. `total` also sizes the list for `aria-setsize`. Return only the
  counted records: an option that belongs after a record, such as an action on its family, is a
  group footer the engine adds (see Grouping below), never an option in the page, and an action
  that belongs after everything is an `@extraOptions` entry with `position: "end"`.
- Options are de-duplicated by key across pages, and a response for a superseded query or reveal is
  dropped, so a loader never checks its `signal` or compares results.
- Rendering is windowed, so a long array costs only the rows on screen.
- A filter change waits the input delay only for a loader that answered with a promise
  (`-internals/coordinators/select-presenter-base.ts`). A recipe never sets `@debounce`.
- `@loadContext` is the loader's inputs: a changed entry reloads the list. Arrays compare by their
  elements, so an equal array derived afresh after a pick never does.

Grouping (`-internals/engine/list-composer.ts`):

- `@groupBy` groups the options. A client source merges every option of a key; a `@load` source
  groups consecutive options, so pages only append. Options with no key form their own
  `undefined` group, and
  the builders return nothing for it. `@groupDividers={{false}}` drops the splitters between
  groups.
- `@groupHeader` and `@groupFooter` build each group's boundaries from its key and options: text,
  an action option (`selectOption(record, { onSelect })`), or nothing. The engine keys, positions
  and describes them, and holds a paged source's last footer back until no more options can load.

Selection (`d-select.gts`, `-internals/engine/list-composer.ts`):

- `@multiple` defaults to `false`. A recipe forwards it; it never flips the default.
- `@valueRecords` gives records for held ids already in hand; `@resolveValues` resolves the rest,
  synchronously or not. The engine normalizes `@value`'s shape and the emitted ids' types.
- Two ids are the same option when their string forms match, so `5` and `"5"` match but `"sam"`
  and `"Sam"` don't. A domain whose ids match loosely passes `@normalizeKey`, such as a
  lowercasing one for usernames. It applies to selection, de-duplication and held-value
  resolution; emitted values keep their own spelling. Most domains need exact keys, so it has
  no default.
- `@extraOptions` adds recipe-owned options ahead of the source's (or at the end, with
  `position: "end"`), from a snapshot of the filter and value. No query filters them and no
  content step sees them. A source option with an extra option's value is dropped, so the
  extra option keeps it; the same record object in both asserts in development.
- `@noneOption` adds the single-select "none" option, worded by the `noneLabel` text. Choosing none
  and choosing nothing are the same value, so while nothing is chosen the field shows that label as
  its value instead of the `placeholder` text. A search finds it by that label, ignoring case;
  a matcher given in `@filterBy` reads records only, so it never decides. `@maximum` and
  `@minimum` cap the selection and announce the limit.
- Offer a none option only when it names a real choice, such as "All themes", "Site default" or
  "Does not repeat". When it would only say that nothing is chosen ("None", "No group"), leave it
  out, give that text as the `placeholder`, and use `@clearMode="button"`.
- `@clearMode` says how the value can be emptied. `"keyboard"`, the default, lets Backspace and
  Delete empty a single selection from an empty query, and Backspace remove the last chip.
  `"button"` adds a clear control. `"never"` is for a single value the field must always hold,
  such as a sort or a choice with no empty state: neither the keyboard nor `clear()` and
  `deselect()` from code empty it, and combining it with `@noneOption` asserts in development. Multi-selects remove chips in every mode.
- `@ariaRequired` says the field is required, for a real form field. It only announces, so a form
  can still let the value be emptied, then validate it. `@clearMode="never"` never implies it.
- Held options stay listed and marked as selected, which keeps the selection reachable for
  assistive technology. `@hideSelected` exists, but keep held options listed unless a design
  needs otherwise.
- An option with an `onSelect` setting is an action: `control.update(async (scope) => …)` runs its work, and
  `scope.selectMany` is a no-op once a later change supersedes it (`SelectUpdateScope` in
  `select-engine.ts`).

Presentation:

- `@caretIcon={{hash open closed}}` sets the caret, and extensions override it as the core
  `caretIcon` config key (`-internals/coordinators/d-select/presenter.ts`,
  `-internals/engine/extensions.ts`). A recipe never tracks open state to draw its own.
- `@texts` (`ariaLabel`, `placeholder`), `@ariaLabelledBy`, `@id` and `@describedBy` name and
  describe the control. A recipe sets its own defaults through `@kindTexts` and forwards `@texts`
  untouched (see [Texts](#texts)).
- `@kindConfig` declares only rules the engine has no argument for.

Shared helpers outside the engine: `makeArray` (`lib/helpers.ts`) normalizes one-or-many values,
`removeAccents` (`lib/utilities.ts`) folds accents, and the `ui-kit/helpers/` badges
(`dCategoryBadge`, `dDiscourseTag`) render domain records. A domain model's statics, such as
`Category.findByIds`, `findByIdsOrLoad`, `asyncFindByIds`, `search`, `searchCategories`,
`matchesSearch` and `asyncFindDescendants`, answer lookups and searches; a recipe calls them instead of wrapping them in a `lib/*-source`
module.

#### Tag recipes

The tag family has three recipes, split by what the pick is for:

- **`DSelectTag`** (kind `select-tag`) picks tags to store on something: topic tags, settings,
  preferences, synonyms. `@value` takes tag objects or names; `@onChange` emits tag objects, or
  stored names with `@emit="names"` (the untranslated name even when search shows a translation).
  Like `DSelect`, it holds one tag unless `@multiple={{true}}`. Creation needs both
  `@allowCreate` and the site's permission. `@maximum` defaults to the site's tags-per-topic and
  `@maximum={{false}}` lifts it;
  a site limit of 0 blocks additions while keeping removal. Search options are
  `@categoryId`, `@ignoreRestrictions` (all tags, not only those usable on topics), `@exclude`,
  `@excludeSynonyms`, `@excludeTagsWithSynonyms` and `@suggestRecent`.
- **`DSelectTagFilter`** (kind `select-tag-filter`) narrows a topic list. Its value is a tag,
  `NO_TAG_ID`, nothing or `ALL_TAGS_ID` (both filter nothing; the ids are exported by the
  module), or several tags with `@multiple` for intersections. It is named "Filter by: tags", and
  with nothing filtered it shows the `placeholder` text, "tags" by default. While browsing it offers the
  "remove filter" (emitting `ALL_TAGS_ID`) and "no tags" shortcuts as `@extraOptions`, then the
  top tags, and never navigates: the call site turns the pick into a URL. A single filter clears
  only through its "remove filter" option; Backspace leaves it alone, since a stray key would
  otherwise change the page. With `@multiple` it holds tags in order and matches them to options by
  name, since an intersection URL holds them by name; it browses and searches as the single
  filter does, with no shortcuts, no tag cap and no name lookup. `@options` replaces the top tags
  and the server search with the caller's own tags. The breadcrumbs pass
  `breadcrumb-tag` and `breadcrumb-tag-intersection`.
- **`DSelectTagGroup`** (kind `select-tag-group`) picks tag groups by name, one unless
  `@multiple={{true}}`. Held groups stay listed, marked selected.

Without an `ariaLabel` text or `@ariaLabelledBy`, a tag picker is named "Tag", or "Tags" when it
can hold more than one (a site limit of one counts), and a group picker "Tag group" or "Tag
groups". The placeholder is only drawn. Every tag recipe takes `@ariaLabelledBy`.

Tags are keyed by id. A tag held by name takes its id once the session knows it: every search
and lookup records the ids of the tags it returns by stored name, and held names nobody has
returned yet are looked up in one request when the value changes (`/tags/filter/search` with
`names[]`). Until then a held name keeps a name key, and search sends only the ids it knows. A
pending or failed lookup never holds up search; a completed one re-keys the held names and
reloads an open list. Signed out, nothing is looked up.

Pasting two or more names separated by `|` adds them at once. Held tags pass through and are
announced as already held. The other names are looked up in one request that applies the
field's rules: a tag the field doesn't allow is skipped, and a name with no tag becomes a new tag
where creation is allowed. An unmet required tag group doesn't block a paste.

Until cleanup, each recipe sets a default `@legacyKind` (`tag-chooser`, `tag-drop` or
`tags-intersection-chooser` with `mini-tag-chooser`, and `tag-group-chooser` with
`tag-chooser`), and call sites that replaced other select-kit components pass their own (the
composer passes `mini-tag-chooser`).

`@exclude` tags are also sent to the server as selected, so results fill with usable tags and
one-per-group rules apply. A side effect, unchanged from select-kit: in the bulk "replace tag"
rows, tags that share a one-per-topic group with the other row's tag are not offered.

**The tag picker's placeholder carries its requirements.** With nothing held, it shows the
required tag group (`requiredTagGroup`), otherwise "Select at least N tags…"
(`minimumPlaceholder`) while `@minimum` applies, otherwise the `placeholder` text. With tags
held, the field after the chips shows the group's remaining count (`requiredTagGroupRemaining`),
then the tags the minimum still needs (`minimumRemaining`), then `addMorePlaceholder` ("Add more
tags…"). A call site's or an extension's `placeholder` replaces only the last step; each step
has its own key, and a step whose text is `""` hands over to the next. At a tag cap of zero the
field says nothing more. The panel's
`minimum` line uses progress wording ("1 of 2 required tags selected"), so it never repeats the
field.

The required group comes from the server's answer to a blank search. So it is unknown before the
list first opens, and stale after the value or the category changes while the list is closed; the
chain then falls back to the minimum or the prompt. The server counts the group's remaining tags
against the ids the search sends (at most 100), so tags held by name are missing from the count
until their names resolve.

The default tag option draws the create option with the `createOption` text (`d_select.create_option`). A custom
`:option` block owns that wording too; the yielded option's `create` tells the create option from
existing tags.

#### Category recipes

The category family has two recipes:

- **`DSelectCategory`** (kind `select-category`) picks categories to store. `@value` takes ids,
  numeric strings or category records; `@onChange` emits records, or ids with `@emit="ids"`. It
  holds one category, like `DSelect`; `@multiple={{true}}` holds several. The rules:
  - `@permission`: `"see"` (the default) offers every visible category, `"create"` only those the
    user can post in.
  - `@uncategorized`: defaults to `true` when multiple, otherwise to the site's
    `allow_uncategorized_topics`.
  - `@subcategories={{false}}` offers top-level categories only.
  - `@exclude` lists categories that are never offered; a held one stays selected. A screen
    with several lists passes each list only the categories the other lists hold.
  - `@scope` and `@prioritize` are the composer's rules. While browsing, they act one level up:
    the category's parent and that parent's children.
  - `@readOnlyCategories` are categories a new topic cannot be posted in. They are shown at the
    top as disabled options with the read-only marker and note, and stay listed while a search
    matches them. A pick of one is refused, even when the category has not loaded. The composer
    passes the category a new topic started from. A category disabled for any other reason is
    not marked read-only.
  - The `placeholder` text is the trigger text with no value; it never names the control.
    In single mode, `@noneOption` adds a selectable "none" option instead, worded by the
    `noneLabel` text.
  - Without an `ariaLabel` text or `@ariaLabelledBy`, the control is named "Category"
    (`categories.category`), or "Categories" (`categories.categories`) when it can hold more than
    one: multiple, with `@maximum` other than 1.
  - `@descriptions` defaults to single mode. `@showAncestors` adds ancestor badges to chips.
  - `@selectDescendants` (the default when multiple) groups a search of two or more characters
    by family and follows each family's category with a footer option that adds the category and
    every level below it, before the rest of the family. The footer draws the category's badge
    with its topic count and "+ Subcategories", and its label speaks the same words. A family
    gets a footer only when its own category is among the results, is not disabled, and has a
    descendant the list could offer.
- **`DSelectCategoryFilter`** (kind `select-category-filter`) narrows a topic list, one level at
  a time. Its value is a category, `ALL_CATEGORIES_ID` or `NO_CATEGORIES_ID` (exported by the
  module), and `@parentCategory` names the level. An empty level, or `ALL_CATEGORIES_ID` ("remove
  filter"), holds nothing and shows the level's name ("categories", "subcategories") as its
  placeholder, which a `placeholder` text from the call site or an extension replaces. The drop is named
  "Filter by: categories" or "Filter by: subcategories", and a held filter follows that name.
  `@noSubcategories` holds `NO_CATEGORIES_ID`, which then offers "remove filter" in its place.
  The filter never navigates; the call site routes the pick. The breadcrumbs pass the identifier
  `breadcrumb-category`.

The picker has one loader, `Category.searchCategories`, which answers from the site without a
request when every category is loaded and asks `/categories/search` otherwise. Both answers use
the same rules and order: browsing lists each category after its parent, siblings by topic count
(or by position when `fixed_category_positions_on_create` is on); a search ranks the server's way
and keeps each family together. A preloaded site answers synchronously with every match at once,
for the engine to window, so typing never waits for the input delay; a lazy site pages by
`opts.page`. The scope's own category and the read-only categories, which the search leaves out,
are extra options. Held ids resolve through `Category.asyncFindByIds`, and a family's footer walks
the tree through `Category.asyncFindDescendants`.

The drop browses and searches through `Category.searchCategories` on every site. A search spans
the whole site at the top level, or the parent's direct children below it, and ranks the
server's way. Browsing lists a level in the site's order (by topic count, or by position when
`fixed_category_positions` is on), and a lazy level pages as the list scrolls, so every category
is reachable. Both leave out the categories the user mutes only through a parent
(`rejectIndirectlyMuted`), the set the navigation drops from its own list; a category muted
directly stays.

Until cleanup, `DSelectCategory` defaults `@legacyKind` to `category-chooser` (single) or
`category-selector` (multiple), and the filter to `category-drop`. Call sites that replaced other
select-kit components pass their own: advanced search passes
`search-advanced-category-chooser` with `category-chooser`, and former multiple selectors pass
`multiple-categories-selector`.

#### User and group recipes

The people family has two recipes, one per data source:

- **`DSelectUser`** (kind `select-user`) picks users from the server's user search, and groups
  or email addresses when asked. `@value` takes usernames, group names or addresses, as one
  string or an array; it holds one unless `@multiple={{true}}`. `@onChange` emits the held
  values and their records, whose `type` (`"user"`, `"group"` or `"email"`) tells them apart:
  arrays when multiple, otherwise one value or `null`. The rules:
  - `@includeGroups` offers groups: the visible ones (`"visible"`), those the user can mention
    (`"mentionable"`) or those they can message (`"messageable"`). `@emails` offers a valid
    typed address as an option.
  - `@exclude` lists usernames and group names never offered, in any case.
    `@excludeCurrentUser` adds the current user. `@includeStaged` includes staged users.
  - Before anything is typed the picker lists the users seen last, below the call site's
    `@extraOptions` when it passes any, and a line above them says that typing finds others (the
    `typeHint` text). Groups are only found by typing. `@listRecent={{false}}` lists nobody, as
    the recipients of a new message do, and the list says "Type to search for users". So does
    `@includeStaged`, because the server doesn't mix recent users with staged ones.
  - `@topicId` or `@categoryId` scope the search, and list that topic's or category's users
    before anything is typed.
  - `@searchParams` adds search parameters: camelCase keys are sent snake_cased, and unset
    keys are not sent. Extensions override it as the `searchParams` config key; the value is
    replaced, not merged, so an extension spreads `current.searchParams`.
  - `@showStatus` shows each user's status in the options.
  - `@load(term)` answers searches in place of the user search, for a call site with its own
    endpoint. It answers in the user search's shape, `{ users, groups }`, as a value or a
    promise, the empty query included, so it decides what is listed before anything is typed.
    The picker still applies `@exclude` and `@excludeCurrentUser`, ranks the results and draws them;
    the loader decides how many, with no cut at six. A search row with `disabled: true` is listed but
    can't be picked, and its `disabledReason` is drawn in its option beside the name. An entry may
    be an option, whose settings apply on top of the picker's. Picked records
    carry the search row's `id` as `sourceId`, and a group's `automatic`. Held names are still looked
    up through the user search. Keep `@load` stable and pass its inputs through `@loadContext`.
  - Held names are looked up together, in one request per value change, and keep the
    spelling they were given. A name nothing resolves stays as typed, with no `type`.
  - Names match in any case, as the server matches them: a held `sam` marks the `Sam` option
    selected, and picking that option removes it rather than adding a second chip.
  - With `@multiple`, pasting a list that has a comma, a newline or an `@` adds every name in
    it at once. The list is split on commas and whitespace, and a leading `@` is dropped. A
    single plain name is typed as usual.
  - Options show the avatar, the username (through `formatUsername`) and the name. In a list that
    mixes users with groups or addresses, groups get a group icon and addresses an envelope,
    and chips speak a type word after a group or an address (`groupType`, `emailType`).
- **`DSelectGroup`** (kind `select-group`) picks from the site's groups, filtered locally.
  A group goes by its full name, with its name on a second line, or by its name alone when the
  full name is missing or the same. Groups are sorted by the name shown, a call site's own
  `@options` included. A search matches either name, whatever the case or accents.
  `@value` and `@onChange` use group ids, or names with `@emit="names"`; both follow it, since a
  name and a string id can't be told apart. `@automatic={{false}}` and `@everyone={{false}}`
  leave those groups out, `@exclude` lists group ids never offered, and `@only` lists the only
  ones offered. `@options` replaces the site's groups for a call site with its own list, as group
  records or options; the other filters still apply, to action options too. Held names
  match their groups in any case. `@noneOption` offers a first option that clears the group,
  as the primary group preference does with the user's own groups. The group page's switcher
  passes the page's groups as `@options`, leads with an "All groups" extra option, and
  navigates in its call site.

Without an `ariaLabel` text or `@ariaLabelledBy`, a user picker is named for what it offers,
one whole string per case ("User", "User or group", "User or email", "User, group or email"),
plural when it can hold more than one. A group picker is named "Group" or "Groups".

Until cleanup, `DSelectUser` defaults `@legacyKind` to both `user-chooser` and
`email-group-user-chooser`, since the second extended the first and answered to both, and
`DSelectGroup` to `group-chooser`.

#### Topic recipes

The topic family has two recipes over one source, the site search, with shared renderers, texts and
held lookups in `recipes/topics/-internals/`:

- **`DSelectTopic`** (kind `select-topic`) is the trigger form, for form fields, modals
  included: its results float over a modal instead of resizing it. `@value` takes topic ids; it
  holds one unless `@multiple={{true}}`. `@onChange` emits numeric ids and the topics: arrays
  when multiple, otherwise one id or `null`.
- **`DSelectTopicList`** (kind `select-topic-list`) is the same source over `DSelectList`, for a
  panel that picks without a trigger. It is multiple unless `@multiple={{false}}`.

Both take `@exclude`, topic ids never offered, such as the topic being worked on. A single held
topic shows the badge of its own category beside its title, which tells similar titles apart
(options also show the parent); chips show the title alone.

Both search as the topic chooser did:

- Nothing is searched until a term is typed. `@additionalFilters` (such as `status:public`)
  joins every query, and lists topics before anything is typed.
- A term also finds a topic by its id or a pasted URL or path on this site
  (`search_for_id`). `@archetype` restricts a typed search to regular topics (the default) or
  messages (`"private_message"`); `@archetype={{null}}` searches every topic the term finds.
- Held ids are looked up together through `Topic.findByIds` (`GET /topics/lookup`), which
  answers every topic the viewer can see, muted or not, unlike a topic list. `@topics` passes
  topics already in hand, which need no lookup. A held id nothing answers for is named by the
  `unresolved` text, "Topic #%{id}".
- Options show the topic's status icons, its title with emoji, and its category badge with its
  parents. Held topics show the title.

Without an `ariaLabel` text or `@ariaLabelledBy`, a topic picker is named "Topic" or "Topics",
or "Message" or "Messages" for messages. Its field invites a title, URL or ID, since a topic is
found only by searching. Until cleanup, `DSelectTopic` defaults `@legacyKind` to
`topic-chooser`; the list, which replaces controls that were never select-kit, has none.

#### Permission recipe

**`DSelectPermission`** (kind `select-permission`) picks one permission from a short list, as a
static select. `@options` takes the permissions as records `{ id, name, description? }` or as
options; each is described by its record's `description` unless the caller's settings give
another. `@value` and `@onChange` use the permission's id. With `@onRemove`, a Remove action
option follows the permissions after a divider; picking it closes the list and calls
`@onRemove` instead of changing the value. A permission picker is named "Permission" unless the
call site names it; the access control names each row's picker after its grantee.

#### Locale recipe

**`DSelectLocale`** (kind `select-locale`) picks one or several of the site's locales, held by
code such as `pt_BR`. It lists `available_locales`, or the `@locales` a call site passes to offer
fewer (only the allowed interface languages, for example). Those can be wrapped with
`selectOption(record, { disabled: true })` to show a locale that can't be picked. Each locale is named in the interface
language (`localized_name`, "Brazilian Portuguese"), and a row adds the language's own name below
it (`native_name`, "Português (BR)") when the two differ. Only that own name carries the
locale's language tag (`lang="pt-BR"`), so a screen reader that follows `lang` reads each name in
its own language. The held value and the chips show the interface-language name. A search matches
either name, ignoring accents. `@value` and `@onChange` use the codes, an array when
`@multiple`. `@noneOption` adds a first row that holds `null`, labelled with `texts.noneLabel`. It
is a typeahead, because the list is long; a call site can pass `@variant` and `@icon`, as the
composer's translation language button does. A locale picker is named "Language", or "Languages"
when it holds several, unless the call site names it.

#### Badge recipe

**`DSelectBadge`** (kind `select-badge`) picks one badge from a list the caller already holds.
`@options` takes badge records (or options of them), `@value` and `@onChange` use the badge's id,
and `@noneOption` emits `null`. Each badge shows its uploaded image, or else its icon, before its
name, in the list and in the trigger; class-style icon names such as `fa-certificate` are
converted. The recipe draws both in its own `:option` and `:selection` blocks, because the select
has no notion of an image, inside the shared `d-select__glyph` (see
[Custom option content](#custom-option-content)). Like any `:selection` block, the glyph is hidden while a typeahead
trigger is focused. Unlike other recipes, it takes no `:option` or `:selection` block from the
call site: drawing every badge the same way is what the recipe is for.

`@descriptions` adds each badge's description under its name in the list, for pickers where the
name alone doesn't say what is being granted. Descriptions may hold markup, so the recipe reads
them as plain text without loading or running anything in them, and cuts one longer than 200
characters short (the server allows 500).

#### Form template recipe

**`DSelectFormTemplate`** (kind `select-form-template`) picks form templates by name. The server
can't search them, so the recipe fetches every template the user can see once, sorts them by
name and hands them to the select as `@options`, which searches them in the list.
`@formTemplateIds` limits the list to those templates, and a new set of ids changes the list
without fetching again. `@value` and `@onChange` use the template's id, or an array of ids with
`@multiple`. The picker is named "Form template", or "Form templates" when it holds several, and
says "No form templates yet" when there are none at all.

#### Color palette recipe

**`DSelectColorPalette`** (kind `select-color-palette`) picks a color palette. `@palettes` takes
the palettes as the server sends them, `{ id, name, colors, is_dark }`. `@value` and `@onChange`
use the palette's id, or `null` for the none option.

- Each option shows the palette's preview, its name and a strip of four colors: background, text,
  accent and selected. A palette lacking one of them gets no strip, never a shorter one, so the
  squares line up across palettes. The field shows a smaller preview and the strip.
- A list holding both light and dark palettes is grouped under "Light" and "Dark", light first.
  A palette that is neither, such as "Theme default", leads without a heading.
- `@activeIds` names the palettes in use. They show an "Active" description whatever the field
  holds, so a pick not yet saved doesn't move it.

The picker is named "Color palette" unless the caller's texts name it. Until cleanup it defaults
`@legacyKind` to `color-palette-picker`.

**`DSelectColorPaletteList`** is the same picker as a single `DSelectList` that stays open. It
takes `@palettes`, `@activeIds`, `@value` and `@onChange` as the field does, and shows the same
rows, grouping and "Active" descriptions. `@hideSelected` leaves the held palette out, for a
page that shows it elsewhere. The new palette modal does that: it draws the held palette with
`PaletteOption`, the recipe's row component, whose optional `@badge` shows "Active".

#### Time zone recipe

**`DSelectTimezone`** (kind `select-timezone`) picks a time zone. `@value` and `@onChange` use the
zone's IANA name, such as `Europe/Lisbon`, or `null` when the field is emptied. With `@multiple`
they use an array of names, and `@maximum` limits how many it holds.

- Zones are named "City, Country", with the country the browser's locale data gives as the
  zone's own. Each row shows the zone's common name, its current time and its offset, with a
  Tomorrow or Yesterday badge when its date differs from the device's. The times refresh each
  time the list opens.
- Only modern zone names are offered. A held legacy alias still resolves and shows.
- Zones are grouped by region. The device's zone leads under its own heading unless it's the one held,
  its region comes next, and UTC comes last. `@suggestDevice={{false}}` lists it like any other,
  for a zone that is somebody else's.
- A search matches the city, the country, the zone's name and its common name, word by word, and
  offsets such as "utc-3" or "+5:30". "gmt" also finds UTC.
- The closed field shows the offset beside the name. A chip shows only the name.

The picker is named "Time zone" unless the caller's texts name it. Until cleanup it defaults
`@legacyKind` to `timezone-input`.

#### Font recipe

**`DSelectFont`** (kind `select-font`) picks a font. `@fonts` takes the fonts as a font setting
lists them, `{ value, name }`, and `@value` and `@onChange` use the font's key, such as
`times_new_roman`.

- The fonts are listed by name, each drawn in its own typeface through its `body-font-*` class.
  The stylesheet gives a font's body and heading classes the same family, so one class serves
  both settings.
- The held font's class sits on the root, so the closed field and the input share one typeface
  and nothing shifts when the input takes focus.

The picker is named "Font" unless the caller's texts name it. Until cleanup it defaults
`@legacyKind` to `font-selector`.

A variant that only changes configuration, such as a chooser used by advanced search, is the same
kind with its own `@identifier`, not a new kind.

A recipe declares the values extensions may override with `@kindConfig`, a hash of its keys and
their base values:

```gjs
<DSelect
  @identifier={{@identifier}}
  @kind="select-example"
  @kindConfig={{hash shownRows=15}}
  @load={{this.load}}
  @onChange={{this.onChange}}
/>
```

- Declare a key only for a rule the engine has no argument for. The caret, for one, is the core
  `caretIcon` (`@caretIcon={{hash open="angle-down" closed="angle-right"}}`), which extensions
  already override.
- `@kindConfig` requires `@kind`, and a key named like a core key asserts. A `null` value counts
  as absent, but the key stays declared.
- The keys are fixed when the select is created; their values stay live.
- Extensions override them with the same `spec.config` as core keys, through `forKind` (or
  `forIdentifier` for one call site). `current` starts from the recipe's base value.

The resolved config, core and recipe keys together, reaches the recipe as a new last argument,
so existing arguments keep their positions:

- `@options` as a function is called as `options(config)`. A zero-argument function still works.
- `@load`, `@resolveValue` and `@resolveValues` get `config` on their second argument.
- `@onChange`, `@onSelect` and `@onDeselect` get `config` on their third argument, `{ reason, config }`.
- `allowCreate`, `createOption`, `createUnresolvedRecord`, `extraOptions` (after its snapshot),
  `valueRecords` as a function, `filterBy`, `groupBy`, `groupHeader` and `groupFooter` get it
  as their last argument.
- The `:selection`, `:unresolved`, `:listHeader` and `:footer` blocks yield it as their last
  parameter, and `:option`, `:groupHeader` and `:groupFooter` as their second, before the
  option or the group.

Code outside `DSelect`, such as markup around it, cannot read the resolved config.

Use `@multiple={{false}}` for single fields. A call site that stores an array adapts between
the recipe's single value and its array boundary; FormKit's tag chooser does this when its
maximum is one.

## Capability parity & gaps

This tracks DSelect against the behaviors it must eventually cover. It is intentionally honest
about what is not built yet, so a consumer can tell "use it" from "not ready." Describe entries
by mechanism.

### Covered

- Single and multiple selection, with chips and per-chip removal (`@multiple`).
- A first-class "none" option on single-select (`@noneOption`, worded by `noneLabel`): a selectable
  option that clears the value to `null`, reads as selected while nothing is chosen, and is what
  the field shows then. Always present while browsing. Under a query it stays only when its label
  contains the query, ignoring case, so a search that matches nothing still reaches the empty
  state.
- Client (`@options`) and server (`@load`) sources; true pagination with tail reveal and an
  optional server ceiling (`@maxLoaded`, uncapped by default); opaque paging cursors;
  `@filterBy` field or predicate; `@minChars` gate (2 or more: any one character already searches); `@debounce` (filter changes only; reveals
  and reloads fetch at once). By default a server source waits the input delay, unless its
  loader last answered without a promise; a synchronous `@load` filters at once, so a recipe
  never needs to toggle `@debounce` itself.
- Create-on-the-fly (`@allowCreate` + `@createOption`); the select's own extra options
  (`@extraOptions`).
- Async value resolution for held-but-unfetched ids (`@resolveValue` / `@resolveValues`) with a
  named unresolved fallback (`@createUnresolvedRecord`, which returns a record carrying the id it
  was given; the select keeps that record as it is). A resolver may answer synchronously, so a
  consumer already holding the record just returns it; `@load` answers queries and is never asked
  "what is this id", so an async source that can mount holding a value needs a resolver.
- `@valueRecords`: already-resolved record(s) for the ids in `@value`, read reactively. It selects
  nothing itself (entries are looked up BY `@value`), but unlike a resolver it may arrive after
  mount, so a consumer loading them itself refreshes every selection surface when they land.
- Multi-select value-type coercion: each emitted id is normalized to its source record's native type
  (so a URL-typed `"5"` and a freshly-picked `3` never emit as a mixed `["5", 3]`); an unresolved id
  passes through unchanged, and `@value` is never mutated (the engine only emits via `@onChange`).
- Per-option settings through `selectOption(record, settings)` (see
  [Options and records](#options-and-records)):
  - `disabled`: arrow keys and PageUp/PageDown reach every option, including disabled and
    cap-disabled ones, and so do Home/End where the control has no text caret. They keep `aria-disabled="true"` and cannot be activated by Enter or
    click. Entry seeding and typeahead auto-highlight still skip disabled options.
  - `description` (string): visible secondary text inside the option, referenced through
    `aria-describedby` alongside its group header. It is excluded from the option's accessible
    name and also renders with a custom `:option` block.
  - `onSelect(control, record)` for action options, which run instead of selecting and keep the
    overlay open unless the action calls `control.close()`.
  - `position: "sticky"` for leading options that stay visible while scrolling, such as a
    "Suggest" action, and `position: "end"` for options after every other one, such as a
    "Remove" action. Both remain options in the same listbox and take part in keyboard
    navigation. Use `:footer` for content outside the listbox.
  - `divider: "before"` or `"after"` for a rule beside an option.
- Selected-option indicator: a multi-select draws a checkbox on every option. A single select shows
  a check beside the held option, with room for it only while it holds a value or its none option.
  `@selectedIcon` names another icon, and `@selectedIcon={{false}}` leaves a single select without
  a marker (it asserts in development on a multi-select).
- Trigger arguments:
  - `@variant`: typeahead, button or static.
  - `@icon`: a leading glyph. Without it, the held option's icon (from `@iconField` or its `icon`
    setting) shows before its label, hidden while a typed term shows.
  - `@iconOnly`: a label-less trigger on the button and static variants. It needs `@icon` and an
    `ariaLabel` text, and is ignored with a warning without either. Its accessible name is that
    text followed by the held value, which the trigger no longer shows.
  - `@caretIcon` swaps the caret, and `@showCaret={{false}}` hides it.
  - `@searchIcon`: a trailing glyph in a search field that is not the trigger (the `button`
    panel's field, the mobile modal's, and DSelectList's). A desktop `typeahead` trigger never
    shows it, and `static` has no search.
  - `@clearMode` and `@disabled`.
  - `@placement` and `@offset` place the overlay.
  - `@openOn="insert"` opens a select that is what its dialog is for.
  - `@onShow` and `@onClose`.
- Custom option and selection markup (`:option` / `:selection` blocks); empty state (the
  `noResults` text / `:empty`); loading skeleton (`@skeletonCount`, and a `:skeleton` block for one
  placeholder row); a muted source-error state with an optional retry (`@retryable`) and an
  `:error` consumer block. On the typeahead variant, `:selection` is only the resting display:
  once the menu opens, the input shows the editable label text. Focus selects that label, so typing
  replaces it; a press in an input that already has focus places the caret, for editing.
- A fixed `:footer` block below the option list (labels, links, action buttons), keyboard-reachable,
  and a `:listHeader` block between the search field and the results, outside the listbox. Both
  yield live state `{filter, query, pending, showingSkeleton, value, hasValue, total, loadedCount,
  maximum, minimum, atMaximum, belowMinimum, remaining, close}` so their content can react (e.g. a
  "plus N more" from `total - loadedCount`). The search fields are described under `DSelectList`.
- `@hideSelected` omits held options from the results without reloading. Held records stay reachable
  as chips; a local static list shows its strip of held records instead. `@panelChips` lists held
  records in the panel even where the options already show them (see "The panel field").
- Selection limits (`@maximum` / `@minimum`, multi-select). `@maximum` is a hard cap enforced at the
  engine's single `select()` chokepoint, so pointer, keyboard and create-on-the-fly are all
  covered. Every unselected option is also disabled at the cap. Action options stay enabled at the
  cap because they never become a value. A group's action header or footer adds options, so it is
  disabled at the cap like any other option. A value seeded over the cap is displayed and
  removable, never trimmed. Pass `@maximum={{false}}` for no
  cap. Numbers below 1 and NaN also mean no cap, with a once-per-select development warning.
  `@minimum` is advisory (message + state only, never blocks removal; the consuming form owns
  submit-time enforcement). Values in `@lockedValues` count toward `@maximum`, so a cap they
  fill leaves nothing to remove. A built-in limit message renders in a dedicated top zone of the panel
  (never stacking with the footer or an error body). Cap-disabled options also reference this message through `aria-describedby`,
  alongside any option description and group header. The limit state is exposed on the engine and
  yielded to `:footer`.
- Extensions through one `d-select-extensions` transformer targeting `@kind` or
  `@identifier` (`content`, `optionAttributes`, `config`, `load` and `change`, see
  [Extension points](#extension-points)); recipe config through `@kindConfig`.
- Groups via `@groupBy` (a field name or `(record, config) => key`). Grouping runs after
  filtering on every render, so an empty group draws nothing and boundaries are always
  recomputed. A client (`@options`) source merges every option of a key into one group, in
  first-appearance order. A `@load` source groups consecutive options instead, so a later page
  only ever appends: it extends the last group or starts new ones, and a key that comes back
  later starts another group. Return a family's records together to keep it in one group. Groups
  are found before held options are hidden, so selecting never renumbers them. Positioned
  options are never grouped.

  Each group may have a header and a footer, built by `@groupHeader` and `@groupFooter` from
  `(key, options, config)`, where `options` are the group's surviving options, frozen. Either
  builder returns text (a `role="presentation"` row), an action option
  (`selectOption(record, { onSelect })`, placed as it is and rendered as a navigable option), or
  nothing; anything else, a bare record included, is a development assertion. Builders run during render, so they must be pure, and they return nothing for an
  `undefined` key. A group with no header of either kind gets an unlabeled splitter instead, a
  purely visual rule that is suppressed at the head of the list. `@groupDividers={{false}}` turns
  splitters off, for groups whose footers already mark where each one ends; positions, set sizes
  and footers are unchanged. Like `@groupBy`, it is read once when the select is built.

  For a `@load` source, the last group's footer waits until no more options can load (the source
  is exhausted, either brake stopped paging, or `@maxLoaded` was reached), so a page that
  continues that group adds options above a footer that is not there yet instead of pushing one
  down. Its builder is not called until then, and after a `@maxLoaded` stop its `options` hold
  only the loaded part. A header on that group sees only the options loaded so far, so a
  whole-group action belongs in a footer. Across pages a builder must keep each boundary's
  presence and kind, changing only its contents; a development warning flags a change, since it
  would shift rows already shown.

  After a search the cursor starts on the first activatable option. An action header leading the
  results is therefore where it starts, and Enter runs it; use a footer when Enter should pick a
  record. An action footer is where it starts only when every option before it is held or
  disabled, and so is an end option, which never shows alone under a query.

  Each option in a group with a text header or text footer references their id-bearing label
  spans through `aria-describedby`, header first. A group with neither carries no group
  description, and action options name their group themselves: so an action header, or an action
  footer without a text header, must name its group. Use a text header when the options need the
  group's name. The window extension keeps a group's text header and footer mounted while any of
  its rows are mounted, so descriptions resolve for every published window and the description
  DOM stays bounded by the window size by construction, even under near-unique `@groupBy`. The
  label span contains only the builder's text and is hidden when a custom `:groupHeader` or
  `:groupFooter` renders, keeping arbitrary block markup out of option descriptions. The engine
  still rejects a string `@groupBy` that names the value field outright.

  Keeping headers mounted guarantees ID references for every published window. During the
  one-runloop transient after an options change (the same stale-window interval the panel guards
  against for a row whose option is gone), a regrouped option
  can briefly reference a header outside the stale mounted set. Assistive technology treats that
  unresolvable ID reference as no description for that runloop.
  `aria-posinset`/`aria-setsize` stay global across groups: per-group numbering carries no
  meaning without nested `role="group"` semantics, which a windowed flat list cannot preserve.
  (The APG-sanctioned structure nests a `role="group"` with `aria-labelledby` between the
  listbox and its options; our flat virtualizer can't window nested group containers, so the
  flat association is the sanctioned fallback; nested groups are a follow-up.)
  **Invariant:** the engine builds its own options (the none and create options, unresolved
  fallbacks, text group headers and footers, and dividers) as kinds no setting and no record
  field can produce, so a caller's record is never mistaken for one. Grouping derives all
  structure itself, and a group's action header or footer is the builder's own option, never a
  copy. `@options`, `@load` and `@extraOptions` list only options a user can pick or run.

### Missing (scheduled)

- **Nested `role="group"` grouping semantics**: the APG-sanctioned optgroup structure (a
  `role="group"` + `aria-labelledby` wrapping each group's options, kept even under virtualization,
  which is what a windowed listbox has to preserve for the structure to mean anything). Requires
  the windowing primitive to position nested group containers; the current flat list uses the
  `aria-describedby` fallback instead.
- **Group-exclusive (radio) selection**: a multi-select where picking an option evicts its
  group-mates from the value. Designed, not implemented.
- **Misc knobs**: hidden native form input; hidden-value exclusion; autofocus without opening;
  a consumer keydown boundary hook.

### Deferred decisions

- **Engine visibility**: `SelectEngine` stays a public headless entry point for now. Whether
  to narrow the sanctioned surface (keep this module exporting only the types and record
  helpers, move the class behind `-internals/engine/`) is deferred until a second renderer
  with real requirements exists: an internal class can be promoted later with one deliberate
  re-export, while a public one cannot be demoted once external code imports it. Revisit in a
  follow-up before external consumers appear.
- **`DIconGridPicker` as the first headless consumer**: the most concrete candidate for a
  second engine renderer: it re-implements filtering, grid keyboard navigation and
  result-count announcements by hand, and already uses the a11y service's announcements, while
  its grid rendering stays its own concern. A spike porting it onto the engine would answer the
  visibility question above with a second real consumer instead of a hypothesis.

### Deferred / out of scope

- **Grid / multi-column layout**: a two-dimensional picker is a separate primitive, not a linear
  select.
- **Full component overrides**: swapping the trigger, filter, or per-option component wholesale
  is intentionally not offered; use the extension points and the `:option` /
  `:selection` blocks.
- **`api.modifySelectKit`**: its callbacks never run on these selects. A select that replaces
  a targeted select-kit component reports a deprecation naming the `d-select-extensions`
  transformer instead.

## DSelectList

Use `DSelectList` for a persistent search and selection surface inside a panel, or for
several independent selects inside one `DMenu`. It is multi by default: pass an array to
`@value` and replace it with the array from `@onChange(next, records, change)`. With
`@multiple={{false}}` it holds one value: `@value` is that value or `null`, a pick replaces it
and `@onChange` receives the new value and its record, or `null` when Backspace or Delete on an
empty search clears it. Like a group of radio buttons, it shows the held value only by its
option, which stays marked selected; pressing that option again changes nothing, and
`@onSelect` reports it. The search
field holds no chip; it is described as "Selected Apple" instead, so a screen reader names the
held value on arrival. Where that option can scroll away, be filtered out or be left out with
`@hideSelected`, the page around the list shows the held value. `dSelect().remove()` rejects
on a single list, since there is no chip to press. `@maximum` keeps its multi meaning, so a list that
must hold one value at a time uses this mode rather than `@maximum={{1}}`, which refuses a
second pick until the first is removed. It shares
DSelect's sources, creation, paste parsing, extensions, selection limits, grouping
(`@groupBy` and `@groupHeader`, with text headers) and value resolution. It has no trigger, overlay lifecycle callbacks or mobile modal.

The list windows its rows, so it handles large result sets and pagination, and scrolls
within `--d-select-list-max-height` (default `20em`).

`@hideSelected` omits held records from results; a multiple list keeps them as chips in the
search field.
Removing a chip restores its option without another source request. Options then drop the
selection marker, which could only ever read unselected. The `:listHeader`
block sits between the search field and results, outside the listbox. It yields the same live
state and resolved config as `:footer`, so a suggested-results heading can show only
when `state.query` is empty. Four fields describe a search, the same way in DSelect:

- `state.filter` is the text in the search field right now.
- `state.query` is the search the visible results are for. While a new search loads, the
  previous results stay on screen and `query` keeps naming their search until the new
  results arrive.
- `state.pending` is true while results are loading (a new search, a reload or the next
  page), from the moment the load starts; for a search, that is the keystroke.
- `state.showingSkeleton` turns true once a search, a reload or the first load runs past the
  loading-feedback delay and skeleton rows replace the results; `query` then names the last
  search that finished. Placeholder rows added below results for the next page do not count.

This works with async `@load` sources. The state yielded to `:listHeader` and `:footer` has no
`close` action, unlike DSelect's. Other blocks are `:option`, `:selection`, `:selectionLoading`,
`:unresolved`, `:empty` and `:error`; see the typed signature in `d-select-list.gts` for
their yielded values. Held values resolve through `@resolveValues`, `@resolveValue` or
`@valueRecords`, as in DSelect.

Nothing takes focus on render. An option press first focuses this select's search and keeps
it there, including when another select previously held focus. The search field and its
chips follow [the panel field](#the-panel-field) model. PageUp and PageDown move by one
window of rows; in a list short enough to mount every row, that is the first or last option. Tab visits the search field,
footer controls, then the next control; neither the chips nor the listbox are Tab
stops. Escape clears a non-empty query, and with none it is left to the page, so a modal
around the list closes on the next Escape. Inside a `DMenu` the menu closes on Escape either
way, as DSelect's own popup does.

Automatic cursor entry needs focus inside the root and room below the cap. With a query the
cursor takes the first match. With an empty query a single list returns to its held value, as
DSelect does when it opens, and only once that row has loaded. Blur clears the cursor and
pending jumps while preserving the query; returning re-seeds it. List-state speech is restricted to the focused select, with a
second ownership check for deferred reports. Adds, removals and batches that add nothing always speak, and so does a
single list's pick ("Selected Apple"), since no trigger reads the new value back. Empty
and error content remains visible while unfocused without live-region roles. An
empty query with no options renders and speaks no empty-result message.

`@texts` (`ariaLabel`, and `searchPlaceholder`, default “Search…”), `@searchIcon` (a trailing
glyph), `@id`, `@describedBy`, `@invalid` and `@disabled` apply to the search input. Its
`aria-controls` exists only while a listbox renders. The root is `.d-select.--list`, takes `...attributes`, and
exposes the same `data-select-id`, `data-value` and `data-name` hooks as DSelect.
`dSelect()` and `PageObjects::Components::UiKit::DSelect.at` accept this root too.

The styleguide's “Two lists in one panel” example uses async tag sources, wrapping
suggestions, a suggested-results header, and a checkbox that mounts the second list.
“Clear all” belongs to that containing panel, which owns both controlled selections.
