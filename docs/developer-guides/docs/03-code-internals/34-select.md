---
title: Build selects with DSelect
short_title: Selects
id: d-select
---

<div data-theme-toc="true"> </div>

`DSelect` is the ui-kit's select: a trigger that opens a searchable list, holding one value or
several. `DSelectList` is the same list without a trigger, always open on the page. Both run on a
headless engine, `SelectEngine`, which holds the options, the held values and the texts. The
components draw it and handle the keyboard, the pointer, focus and screen readers.

This page is the usage guide. The argument reference is the `Args` block in
`frontend/discourse/app/ui-kit/select/d-select.gts`, and the engine's inputs are
`SelectEngineInit` in `ui-kit/select/-internals/engine/types.ts`. Maintainer notes are in
`ui-kit/select/README.md`.

## Getting started

```gjs
import DSelect from "discourse/ui-kit/select/d-select";

<template>
  <DSelect
    @options={{this.fruits}}
    @value={{this.fruitId}}
    @onChange={{this.changeFruit}}
    @texts={{hash ariaLabel="Fruit"}}
  />
</template>
```

A select is controlled: the caller owns `@value` and applies what `@onChange` reports. A single
select holds one id or `null`. With `@multiple={{true}}` it holds an array.

Give every select a name of its own: an `ariaLabel` text, a `caption` text (drawn in the trigger, see
[Captions](#captions)), or `@ariaLabelledBy` with the id of a caption already on the page. A
wrapping `<label>` does not name the control.

### Changing arguments

A select follows its arguments: change one and the select shows the result. A few can't change,
because the select is built around them. Render a new select instead:

- `@variant`, `@kind`, `@identifier`, `@valueField` and `@normalizeKey`;
- whether `@load` is given;
- which keys `@kindConfig` and `@kindTextWrappers` have, and which texts of its own a recipe adds
  in `@kindTexts`. Their values can change.

Changing one of these throws in development and in tests. Production keeps what the select was
created with. `@normalizeKey` is compared by identity, so a getter that builds a new function on
each read counts as a change.

A few changes take effect later or not at all:

- A new `@load` function answers the next query. To ask again at once, change `@loadContext`.
- A new `@resolveValue`, `@resolveValues` or `@createUnresolvedRecord` is asked only about values
  without an answer yet.
- `@placement`, `@offset`, `@menuGroupIdentifier` and where a `@menuItem` opens are read once by
  the menu, when the select is created.
- `@openOn` acts only once, when the select first appears.

## Options and records

The select lists **options**, the things the user chooses among (see
[Naming collection arguments](02-ui-kit.md#naming-collection-arguments)). Pass your **records**
as they are, and each becomes an option. To give one settings, wrap it with `selectOption`:

```js
import { selectOption } from "discourse/ui-kit/select/select-engine";

const options = [
  { id: 1, name: "Apple" },
  selectOption({ id: 2, name: "Banana" }, { disabled: true }),
];
```

`@valueField` (default `id`) and `@labelField` (default `name`) say which fields of a record are
its value and its name. `@iconField` and `@descriptionField` draw an icon and a description from a
record field. They have no default, so a record's `icon` or `description` field draws nothing
until it is named.

An option's settings are what it does beyond standing for its record:

- `label`: the option's name, in place of the record's `@labelField`. `""` names it nothing.
- `icon`: a glyph drawn before the name, in place of the record's `@iconField`. `""` draws none.
- `disabled`: the option is listed and reachable with the arrow keys, but can't be picked.
- `description`: secondary text under the name. It is referenced through `aria-describedby` and
  is never part of the name. `""` draws none.
- `position`: `"sticky"` or `"end"` (see [Position](#position)).
- `divider`: `"before"` or `"after"` (see [Dividers](#dividers)).
- `onSelect(record, control)`: makes the option an action. Picking it runs the callback with the
  record and the select's [control](#the-control), and selects nothing. The list stays open unless
  the callback calls `control.close()`.

`option.with(settings)` returns an option for the same record with the settings merged. In it,
`undefined` keeps a setting and `null` clears it. `option.settings` holds what an option was
given. An unknown setting, or a `position` or `divider` value other than those above, asserts in
development.

### Records never carry behaviour

A record's own fields never change what its option does. A `disabled`, `description`,
`onSelect` or `sticky` field on a record is plain data. Only `selectOption` settings make an
option disabled, described, positioned or an action. Development builds warn when a bare record
carries an `onSelect` function or a `sticky` field.

The same holds wherever an option is accepted: `@options`, a loader's answer, `@extraOptions`,
`@createOption`, extension steps, group builders, `@parsePaste`, and the control's `select` and
`selectMany`.

Blocks and extensions receive options, so read a record's data through `option.record`, never
`option.name`. In TypeScript a forgotten `.record` fails to compile. In JavaScript it is simply
`undefined`. `recordOf(entry)`, from `select-engine.ts`, returns the record behind an entry,
wrapped or not. A listed record is never copied or mutated.

Development builds also assert when:

- an entry has neither its value nor its label field (an option spread into a plain object loses
  its record);
- the same record object is listed twice;
- a loader answers `{ items }` instead of `{ options }`;
- `@options` is neither an array nor a function.

A repeated value keeps the first option.

### Position

- `"sticky"` options lead the list, ahead of the none option and the extra options. They stay in
  view while the list scrolls and are never grouped. They are still options in the same listbox.
- `"end"` options follow everything else, after the last group and its footer. While a paged
  source can still grow, they wait for its last page, but `aria-setsize` already counts them.
  Under a query they never show alone, so a search that matches nothing reaches the empty state.

`position` here is the setting. A record field with the same name, such as a category's numeric
`position`, moves nothing.

### Dividers

`divider: "before"` or `"after"` draws one rule between an option and its neighbour. A gap holds
at most one rule, and none is drawn at either edge of the list. Dividers take no index, and the
keyboard passes over them.

`@extraOptions` adds options of your own ahead of the source's. It is a function of the filter
snapshot and the config, so an end action with a rule above it reads:

```js
@action
extraOptions(snapshot, config) {
  return [
    selectOption(
      { id: "remove", name: i18n("my_plugin.remove") },
      {
        position: "end",
        divider: "before",
        onSelect: (_record, control) => {
          control.close();
          this.args.onRemove();
        },
      }
    ),
  ];
}
```

No query filters extra options. A source option with an extra option's value is dropped.

The snapshot holds the held `value` and `hasValue`, and two searches:

- `filter` is the text typed now.
- `appliedFilter` is the search the listed options answer. While a slow search loads, the
  previous options stay on screen and `appliedFilter` still names their search.

An option that belongs with the rows, such as a shortcut shown only while browsing, should check
`appliedFilter`. Otherwise it can show up above results from another search.

## Loading from a server

`@options` is a local list, which the select filters itself. `@load(query, opts)` asks a server.
It returns an array of records or options, or `{ options, total?, hasMore?, cursor? }` to page:

- A plain array is the complete answer.
- `opts.offset`, `opts.limit` (a page-size hint) and `opts.page` (1-based) say which page is
  asked. `opts.cursor` is the `cursor` of the previous page, passed back unchanged.
- `hasMore: false` ends paging. `hasMore: true`, or a `total` above the loaded count, asks for
  another page when the list scrolls to its end, or when none of the loaded options is left to
  show, as with `@hideSelected`. `total` also sizes the list for `aria-setsize`.
- Two pages in a row that add nothing new stop paging, whatever the source says.
- `@maxLoaded` shows at most that many options, stops paging there, and shows a hint to narrow
  the search. The loader isn't told the cap, so a page can bring more rows than are shown; the
  select keeps them, and changing the cap needs no request. Lists have no ceiling by default.
  Rendering is windowed, so a long list costs only the rows on screen.

The select drops answers for a query the user has moved past, and de-duplicates options by value
across pages. A loader never checks its `signal` for that.

Keep `@load` stable for the component's lifetime. Pass the inputs it depends on through
`@loadContext`, for example `@loadContext={{hash categoryId=this.categoryId}}`. The loader receives
a frozen snapshot of it as `opts.context`, and a changed entry reloads the list. An array entry
compares by its elements, so an equal array built on every render doesn't reload. Other values
compare by identity.

`@minChars` waits for that many characters before searching. A loader that answers with a promise
waits for the user to stop typing (`@debounce`). One that answers at once filters at once. Clearing
the search never waits, so a loader that answers the empty search at once shows its answer with
the keystroke.

While a new search loads, the previous results stay on screen. That includes results from another
source: after `@loadContext` changes, or when a loader that answered at once answers the new
search with a promise. Placeholder rows replace them only if the answer is slower than the loading
delay. They show at once for the first page, and after a search that found nothing. Once shown,
they stay for a moment even when the answer lands right away, so they never flash.

While a search is loading, Enter selects nothing and announces "Still loading…". The user presses
Enter again once results arrive.

## Held values

The select shows the held values even before the list loads. For each value, the first source
that knows it gives its record:

1. `@valueRecords`: records you already hold for those values. They may arrive after the select
   renders.
2. The local `@options`.
3. The extra options.
4. The newest record seen for it: a pick, a resolver's answer or a loaded page.
5. The option itself, for a value that only an extension's `content` step or an extra option
   adds under a query.
6. A fallback named by the `unresolvedValue` text. `@createUnresolvedRecord` builds your own.

`@resolveValue` and `@resolveValues` look up values no source has yet. They may answer at once or
with a promise. A select backed by `@load` that can render already holding a value needs
`@valueRecords` or a resolver, since `@load` answers queries, not values.

Two values are the same when their string forms match, so `5` and `"5"` match. Pass
`@normalizeKey` for values that match more loosely, such as usernames in any case. A record's
value must never change in place.

A single select lists its held value first when the list opens, even if no loaded page has it. A
multi-select shows its held values as chips instead. Held options stay listed and marked as
selected, which keeps them reachable for assistive technology. `@hideSelected` leaves them out of
the list, but use it only when a design needs it.

### Markers

A multi-select draws a checkbox on each option. A single select draws no marker; `aria-selected`
tells assistive technology which option is held. `@markerIcon` changes the marker:

- An icon, such as `"check"`, shows on held options only.
- A pair, `(hash selected="far-circle-dot" unselected="far-circle")`, shows `selected` on held
  options and `unselected` on the others, and animates between them. Any two icons work.

An extension sets the same values with a `markerIcon` config step. Markers are decorative and
hidden from assistive technology.

## Creating options

`@allowCreate` and `@createOption(filter, config)` let the user add what they type.
`@createOption` returns the record the new option stands for. Name it by its value, without an
"Add" prefix: the select draws a plus icon and the `createOption` text ("Add “…”") around it.

- The create option comes after the sticky, none and extra options, before the source's options.
- It isn't offered when a loaded option's label matches the typed text, ignoring case, or when
  the record `@createOption` returns has a loaded option's value. `@allowCreate` can add rules of
  its own.
- Until something is typed, a line above the options says the list takes new values (the
  `typeHint` text).
- `@createOption` must return the held value's own value when it is given that value, so an added
  value is still listed when the list reopens.

## Choosing a variant

- **`static`** for a short, fixed list. It has no search field. Typing a letter moves to the next
  option whose name starts with it.
- **`typeahead`** (the default) for a longer list, and for any list that grows with the site's
  data. Use **`button`** instead when the trigger must stay a button. Typing a letter on it opens
  the list with the letter in its search.

About 10 options is a good point to switch from `static` to `typeahead`. It's a recommendation, not
a rule.

The variant isn't dynamic. A select keeps the variant you pass and never switches on its own when
the number of options changes, so pick the one that fits the size the list can reach.

## Limits, none and clearing

- `@maximum` caps a multi-select. At the cap every unselected option is disabled, while action
  options stay enabled. A value already over the cap is shown and can be removed.
  `@maximum={{false}}` means no cap. Locked values count toward it.
- `@minimum` is advisory. It shows a message but never blocks removal. The select doesn't enforce
  it, so the code that uses the value must check it.
- `@noneOption` adds an option that holds `null`, worded by the `noneLabel` text. While
  nothing is chosen, the field shows that label. Offer it only when it names a real choice, such
  as "All themes" or "Site default". When it would only say that nothing is chosen, leave it out,
  give that text as the `placeholder`, and use `@clearMode="button"`.
- `@clearMode` says how the value can be emptied. `"keyboard"`, the default, lets Backspace and
  Delete empty a single select from an empty query. `"button"` adds a clear control. `"never"` is
  for a single value the field must always hold: neither the keyboard nor the control's `clear()`
  and `deselect()` empty it. A multi-select removes chips in every mode.
- `@ariaRequired` says the field is required. It only announces, so a form can still let the
  value be emptied and validate it later.

### Held values that can't be removed

`@lockedValues` lists held values of a multi-select that no change may drop, such as groups a
setting requires.

- Removing a locked value does nothing, from a chip, an option, the keyboard, an extension or
  the control.
- Clearing removes the other values and keeps the locked ones. With only locked values held, the
  clear button hides.
- Locked chips show a lock in place of ×, keep their focus, and carry `aria-disabled="true"`.
  Their options stay selected but disabled.
- The locked values must be part of `@value`: the select never adds one. Development builds
  assert when the list isn't an array, isn't held, or is given to a single select.

## Changes and picks

Three callbacks report selection, each with `(value, records, change)`. A single select passes one
value and its record; a multi-select passes arrays. `change` is `{ reason, config }`, and `reason`
is `"clear"` for a clear.

- `@onChange` gets the whole next value whenever it changes. Picking the held value again changes
  nothing, so it isn't called.
- `@onSelect` gets the values picked, including a held one picked again. A pasted batch is one
  call.
- `@onDeselect` gets the values that left: removed, cleared, or replaced by a single select's new
  pick.

They run in that order: `@onChange`, then `@onDeselect`, then `@onSelect`.

## Grouping

`@groupBy` sorts the options into groups. Pass the name of a record field, or a
`(record, config) => key` function. Options with the same key share a group. Options whose key is
`undefined` form a group of their own that has no name.

- A local source puts every option of a key in one group. Groups appear in the order their first
  option does.
- A `@load` source groups consecutive options, so a later page only adds to the list. Return a
  group's records together to keep them in one group.

The list is grouped after it is filtered, so a group with no matching options isn't shown.

### Group headers and footers

`@groupHeader` builds the row shown above each group, and `@groupFooter` the row shown below it.
Each is a function that receives the group's key, its options and the config, and returns one of:

- text, shown as a label the user can't pick, such as "Fruit";
- an action option, `selectOption(record, { onSelect })`, shown as a row the user can pick to act
  on the group, such as "Select all fruit";
- nothing, for no header or footer on that group.

To change how they look, use the `:groupHeader` and `:groupFooter` blocks (see
[Custom option content](#custom-option-content)).

```gjs
const groupHeader = (key) =>
  key === undefined ? null : i18n(`my_plugin.food_types.${key}`);

<template>
  <DSelect
    @options={{this.foods}}
    @groupBy="type"
    @groupHeader={{groupHeader}}
    @value={{this.food}}
    @onChange={{this.setFood}}
  />
</template>
```

- Return nothing for the `undefined` key. Those options don't belong to a group, so there is
  nothing to name.
- The functions run while the list renders, so they must only build a result and never change
  state.
- With a `@load` source, a header sees only the options loaded so far. The last group's footer
  appears once no more options can load. So an action on the whole group belongs in a footer.

### Lines between groups

When a group has no header, nothing would show where it starts. So by default the select draws a
thin line above it, separating it from the group before. A group with a header doesn't get the
line, because its header already marks the start. The first group never gets one.

`@groupDividers={{false}}` turns those lines off. Use it when you group the options only to give
groups a footer, and the list should still read as one continuous list.

### Accessibility

Each option in a group with a text header or footer is described by that text. A group's action
option is read by its own label, so the label must name its group. After a search, the cursor
starts on the first option it can activate. An action header leading the results is that option,
so use a footer when Enter should pick a record.

## The trigger

### Width

A select that takes typing or holds several values fills its row. One whose trigger is a button
holding one value is as wide as that value. The call site's stylesheet sets the limit:

- A multi-select fills the row up to `var(--form-kit-max-input)`. In a modal it fills the row.
- A toolbar, a filter bar or a table cell keeps a narrower width.
- A single select that needs a fixed width uses `--form-kit-medium-input` or
  `--form-kit-large-input`.

### List width

The list that opens below the trigger is never narrower than the trigger. Nor is it narrower than
`--d-select-menu-min-width` (default `12em`), unless that is past the ceiling. It widens to fit its
widest option, description or block, such as the footer, up to `--d-select-menu-max-width`
(default `400px`) and the screen's width. Past that, they wrap. It doesn't shrink as you type or
scroll, and it keeps its width when it opens again. Set either variable on the select's
`@contentClass` when a list needs a different floor or ceiling.

### Compact triggers

`@maxVisibleChips={{N}}` limits a multi-select trigger. Zero shows the held count. A positive N
shows the first N chips, then `+K` for the rest. The control is then named "Label, K selected".
A trigger whose chips can't be removed is described by a hidden list of every held label.

### Captions

The `caption` text draws a word at the start of the trigger that names the control whatever is
held, such as `Fruit  Apple`, or with `@maxVisibleChips={{0}}` the menu-like `Fruit  2`. The
trigger then reads the caption followed by the held value, and `ariaLabel` isn't needed. A caption
can't be combined with `@ariaLabelledBy` or `@iconOnly`; development builds assert on both.

### Inside a menu

A select inside a dropdown menu, next to the menu's buttons, passes `@menuItem={{true}}`. Its
trigger looks like the menu's other items, and its list opens beside the row like a submenu. A menu
that opens its own submenus gives them a group identifier, and the select passes the same one as
`@menuGroupIdentifier`, so only one of them is open at a time.

## The panel field and the keyboard

Wherever the list stays visible (a button select's popup, the mobile modal, and `DSelectList`), the
panel has a search field. Held chips sit inside it where the options alone can't show every held
value: in the mobile modal, for a `@load` source, with `@hideSelected`, and in a multiple
`DSelectList`. `@panelChips={{true}}` asks for them elsewhere.

The field is one Tab stop. Its input is an expanded combo box that drives the list through
`aria-activedescendant`. It stays a combo box even though the list is always shown: VoiceOver in
Safari reads the option `aria-activedescendant` points at only from a field with the combobox
role, and says nothing while a search or text field moves through the list.

From the input:

- Up, Down, PageUp, PageDown and Enter move through the results and pick. While the list is open,
  Enter never submits a form around the select.
- Home, End, Left and Right move the caret and leave the results.
- Left at the start of the input enters the chips (Right on a right-to-left page).
- Backspace on an empty query removes the last chip, or clears a single value. A multi-select
  field without chips leaves the selection alone.
- Escape closes a popup or the modal. In `DSelectList` it clears the query, and with no query it
  is left to the page.

From a chip:

- Left and Right move between chips. Moving past the last one returns to the input.
- Backspace or Delete remove the chip and move focus to its neighbour.
- Enter, Space or a press remove the chip and return focus to the input.
- Tab and Shift+Tab leave the field.

Adds and removals are announced ("Added Apple", "Removed Apple").

Screen readers on phones ignore `aria-activedescendant`. When a screen reader drives an iOS or
Android device, the select moves real focus through the results instead.

Remove targets are at least 24px, and 44px in the mobile modal. The field scrolls within
`--d-select-field-max-height` (default `8em`), and the whole panel within
`--d-select-panel-max-height` (default `min(32em, 70dvh)`).

Two surfaces list the held values in a separate strip instead of chips:

- **The static variant**, which has no search. A desktop static list with local `@options` shows
  held values as checked options, unless it passes `@hideSelected` or `@panelChips`.
- **A compact desktop typeahead** (`@maxVisibleChips`). Left at the start of its input opens the
  panel at the strip's last chip.

## Texts

Every text a select draws or speaks can be set by the call site and overridden by an extension:
names, placeholders, panel messages, announcements, button labels and counts. A record's data and
an option's `description` are not texts.

### Setting a text

`@texts` takes a hash. Each entry replaces only its own text:

```gjs
<DSelect @options={{this.fruits}} @texts={{hash ariaLabel="Fruit" noResults="No fruit matches"}} />
```

Every text accepts three forms:

- **A translated string**, used as given: `(i18n "my_plugin.fruit_empty")`.
- **A translation key**, `(hash translationKey="my_plugin.results")`, or `{ translationKey }` in
  JavaScript. The select fills it with the text's values, so plurals and word order stay right.
  Use it for a text the select passes values to.
- **A function** `(values, context) => string`. It returns `""` for no text, or `null` or
  `undefined` to hand back to the default.

`count` is always a number. A message fills only the placeholders it has, so extra values are
harmless. The context holds `kind`, `identifier`, `multiple` and `text(key, values)`, which
renders another text. For the text being evaluated, `text` returns the layer below.

### No text

`""` means "no text". The select then leaves the place out: a drawn text isn't rendered, an
attribute is omitted, and an announcement is skipped. Two exceptions:

- `noResults: ""` drops the text but keeps the element that records the result count.
- **Required texts** name a control or a group, so they can't be empty: `ariaLabel`, `clear`,
  `clearAll`, `retry`, `removeSelected`, `chipsLabel`, `stripLabel`, `footerLabel`,
  `labelWithValue`, `labelWithCount`, `unresolvedValue`, `createOption`, `removeHint`,
  `lockedHint` and `loadError`, plus `noneLabel` and `loadingLabel` while their option is on. An
  empty one asserts in development and falls back to the default in production.

A computed value that is `""` when unset needs `|| undefined` to keep the default.

### Layers

From lowest to highest, per entry:

1. the select's default;
2. `@kindTexts`, the defaults of a component built on `DSelect` (one object, or a list of layers,
   lowest first);
3. the call site's `@texts`;
4. the `texts` of `config` extensions: `forAll`, then `forKind`, then `forIdentifier`.

A component built on another passes `@kindTexts` as a list, inner first. Each layer stays apart,
so a function in the outer layer can build on the inner one: `context.text(ownKey)` reads the
inner entry for the same key, and returning `null` or `undefined` hands the key back to it. A
spread (`{ ...INNER_TEXTS, placeholder: … }`) replaces the inner entry instead.

```js
kindTexts = [
  INNER_TEXTS,
  {
    placeholder: (values, context) =>
      `${context.text("placeholder")} ${i18n("my_plugin.optional")}`,
  },
];
```

An extension's `config` step reads the merged entries so far as `current.texts`.
`@kindTextWrappers` get the final say over a key, after every layer.

`@noneOption` and `@loadingStatus` turn the none option and the loading line on. `noneLabel` and
`loadingLabel` only word them, so rewording them never turns a feature on.

Code that draws a text itself, such as a block, reads it with `renderSelectText(config, key,
values)` from `select-engine.ts`, using the `config` the block receives.

In TypeScript, `@texts` accepts only known keys, so a misspelled key fails type checking.
Development builds assert on an unknown key in `@texts`, a wrong entry type, a string containing `%{`, a
failing function, two texts that read each other, or an empty required text. They warn about a
`{ translationKey }` missing from the locale, and about a plain string that is a translation key.

### Text keys

| Key                                                           | Default                                                                                                      | Values                                                 | Where                                                                                                                                                          |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ariaLabel`                                                   | "Options"                                                                                                    |                                                        | Names the trigger, the list and the panel. Required                                                                                                            |
| `caption`                                                     | none                                                                                                         |                                                        | Drawn at the start of the trigger, and names the control. See [Captions](#captions)                                                                            |
| `labelWithValue`                                              | `d_select.label_with_value`                                                                                  | `label`, `value`                                       | Name of a button trigger, or a disabled static one, while a value is held. Required                                                                            |
| `labelWithCount`                                              | `d_select.label_with_count`                                                                                  | `label`, `count`                                       | Name of a compact multi trigger. Required                                                                                                                      |
| `placeholder`                                                 | "Select…", or "Add…" when multiple                                                                           |                                                        | Trigger and input with nothing held, unless a none option shows instead                                                                                        |
| `addMorePlaceholder`                                          | "Add…"                                                                                                       | `selected`, `minimum`, `maximum`                       | Multi-select input after the chips, while another value can be added. `maximum` is left out when uncapped                                                      |
| `searchPlaceholder`                                           | "Search…"                                                                                                    |                                                        | Panel and modal search field                                                                                                                                   |
| `noResults`                                                   | "No results for “…”" while a query is typed, otherwise "No results found"                                    | `query`                                                | Empty state, drawn and announced                                                                                                                               |
| `minChars`                                                    | `d_select.min_chars`                                                                                         | `count`                                                | Drawn and announced below `@minChars`                                                                                                                          |
| `maximum`                                                     | `d_select.maximum`                                                                                           | `count`                                                | Limit line at `@maximum`, announced                                                                                                                            |
| `minimum`                                                     | `d_select.minimum`                                                                                           | `count`, `selected`                                    | Limit line below `@minimum`, announced                                                                                                                         |
| `maxLoaded`                                                   | `d_select.max_loaded`                                                                                        |                                                        | Hint at `@maxLoaded`, announced                                                                                                                                |
| `noneLabel`                                                   | "None"                                                                                                       |                                                        | The none option, and the field's value while nothing is chosen                                                                                                 |
| `loadingLabel`                                                | "Loading…"                                                                                                   |                                                        | Loading line, with `@loadingStatus`                                                                                                                            |
| `loadError`                                                   | `d_select.load_error`                                                                                        |                                                        | Error box. Required                                                                                                                                            |
| `retry`                                                       | `d_select.retry`                                                                                             |                                                        | Retry button. Required                                                                                                                                         |
| `unresolvedValue`                                             | `d_select.unresolved_value`                                                                                  | `value`                                                | A held value nothing resolved. Required                                                                                                                        |
| `createOption`                                                | "Add “…”"                                                                                                    | `label`                                                | The create option. Required                                                                                                                                    |
| `typeHint`                                                    | With `@allowCreate`, "Search or add a new one", or "Type to add a new one" in an empty list; otherwise none  | `creates`, `listed`                                    | What typing is for, while nothing is typed. Announced once per opening. Not shown at `@maximum`, below `@minChars`, at `@maxLoaded` or on the `static` variant |
| `clear` / `clearAll`                                          | `d_select.clear` / `d_select.clear_all`                                                                      |                                                        | Clear control, single / multiple. Required                                                                                                                     |
| `chipsLabel` / `stripLabel`                                   | `d_select.chips_label` / `d_select.strip_label`                                                              |                                                        | Chip list / selection strip. Required                                                                                                                          |
| `removeSelected`                                              | `d_select.remove_selected`                                                                                   | `item`                                                 | Remove buttons on touch devices. Required                                                                                                                      |
| `removeHint`                                                  | `d_select.remove_hint`                                                                                       |                                                        | Remove hint on chips and the strip. Required                                                                                                                   |
| `lockedHint`                                                  | `d_select.locked_hint`                                                                                       | `item`                                                 | A chip, strip item or option that can't be removed. Required                                                                                                   |
| `chipsHint` / `selectedOptionsHint`                           | `d_select.chips_hint` (`d_select.chips_hint_rtl` on a right-to-left page) / `d_select.selected_options_hint` | `rtl`                                                  | Input description beside chips                                                                                                                                 |
| `selectedCount`                                               | `d_select.selected_count`                                                                                    | `count`                                                | Compact count description                                                                                                                                      |
| `compactCount` / `moreChips`                                  | `d_select.compact_count` / `d_select.more_chips`                                                             | `count`                                                | Count with `@maxVisibleChips={{0}}` / overflow badge                                                                                                           |
| `footerLabel`                                                 | `d_select.footer_label`                                                                                      |                                                        | Panel footer group. Required                                                                                                                                   |
| `optionSelected`, `optionAdded`, `optionRemoved`              | `d_select.option_selected`, `option_added`, `option_removed`                                                 | `item`                                                 | Announced                                                                                                                                                      |
| `optionsAdded`, `optionsNotAddedHeld`, `optionsNotAddedLimit` | `d_select.options_added`, `options_not_added_held`, `options_not_added_limit`                                | `count`                                                | Parts of a batch announcement                                                                                                                                  |
| `optionsRemoved`                                              | `d_select.options_removed`                                                                                   | `count`                                                | Announced when a clear that keeps locked values removes several                                                                                                |
| `bulkAddSummary`                                              | `d_select.bulk_add_summary`                                                                                  | `added`, `not_added`                                   | Joins the batch parts                                                                                                                                          |
| `allAlreadySelected`                                          | `d_select.all_already_selected`                                                                              |                                                        | Announced when a batch adds nothing because every value was already held                                                                                       |
| `selectionCleared`, `updatingSelection`, `pasteCancelled`     | `d_select.selection_cleared`, `updating_selection`, `paste_cancelled`                                        |                                                        | Announced                                                                                                                                                      |
| `resultsCount`, `resultsLoaded`                               | `d_select.results_count`, `results_loaded`                                                                   | `count`                                                | Announced                                                                                                                                                      |
| `filteredResults` / `filteredResultsAll`                      | `d_select.filtered_results` / `filtered_results_all`                                                         | `results`, `query`, `selected` / `results`, `selected` | Announced count, with its query and how many are selected                                                                                                      |
| `selectedOfResults` / `noneOfResultsSelected`                 | `d_select.selected_of_results` / `none_of_results_selected`                                                  | `count` / none                                         | The "selected" part of that count                                                                                                                              |
| `stillLoading`, `loadingMore`, `loadingComplete`              | `d_select.still_loading`, `loading_more`, `loading_complete`                                                 |                                                        | Announced                                                                                                                                                      |

## Custom option content

Named blocks control what the select renders: `:option`, `:selection`, `:selectionLoading`,
`:unresolved`, `:groupHeader`, `:groupFooter`, `:skeleton`, `:empty`, `:listHeader`, `:footer`
and `:error`.

**Supply a block only when an argument can't express the content.** `@labelField`, `@iconField`,
`@descriptionField`, `@markerIcon`, `@icon` and `@texts` cover most needs. The select draws an
option's icon before the content of `:option` and `:selection`, so those blocks never draw it
again.

Every block lands inside markup the select keeps. The option's role, its selected and disabled
state, its position, the empty state's announcement and the error state's `role="alert"` are all
still handled for you.

`:option`, `:selection` and `:unresolved` yield `(option, config)`. The option is the resolved
option: what the select made of every source that knows the value. Read what the select shows from
it (`option.label`, `option.icon`, `option.description`), and your data from `option.record`:

```gjs
<:option as |option|>
  {{#let option.record as |fruit|}}
    {{option.label}}
    <span class="fruit-origin">{{fruit.origin}}</span>
  {{/let}}
</:option>
```

`:option` also draws the create option and action options. `option.create` marks the create
option, and `option.action` holds an action option's handler:

```gjs
<:option as |option config|>
  {{#if option.create}}
    {{renderSelectText config "createOption" (hash label=option.label)}}
  {{else}}
    {{option.label}}
  {{/if}}
</:option>
```

`:groupHeader` and `:groupFooter` draw every group header and footer, and yield
`(option, config, group)`. `group.key` is the group's key, and `option.action` tells an action
header or footer from a text one.

`:empty` yields the same state as `:listHeader` and `:footer`. Read `state.appliedFilter`, the
search the empty result is for, rather than `state.filter`, which may already hold a newer
keystroke. The empty state announces what the block renders.

`:error` yields the error and a `retry` action. The select's own retry button shows only when no
block is given.

A block that draws a picture before the name wraps it in `d-select__glyph`, so icons and images
share one size, `--d-select-glyph-size` (default `1em`).

### Blocks that interact

- **`:footer` outlives the list.** It renders while loading, when empty and after an error too.
  Read the yielded `total` and `loadedCount` before assuming there are options.
- **A group block doesn't replace the option description.** Each option is described by its
  group's text, not by the block's markup. Keep a text footer short, and never end it with a bare
  number, which runs into the spoken position.
- **A group block never names an action option.** The action's label is its spoken name, and the
  block's drawing is hidden from screen readers. So the label must contain the words the drawing
  shows.

### Accessibility rules for block content

- Icons from the icon helper are hidden from screen readers. Don't label one in an option whose
  text already names it.
- Give avatars and other decorative images an empty `alt`, or the option's name is doubled.
- Without touch, a chip's remove button is named by what `:selection` renders, so an icon-only
  chip is announced as a bare remove button. On touch devices the button of a chip that can be
  removed is named by the `removeSelected` text and the plain label instead.
- Never render a trailing bare number. It is read as part of the option's name.
- No interactive content in `:option`, `:groupHeader` or `:groupFooter`. A click on it runs the
  option's action. An action belongs in an action option.
- `:selection` is the only block whose presence changes behaviour. On a desktop typeahead, the
  label moves out of the input until the field is focused.

## Extending selects from themes and plugins

Themes and plugins change selects through one value transformer, `d-select-extensions`. Its value
is a registry, and each registration names the selects it reaches:

- `forAll(setup)` reaches every select.
- `forKind(kind, setup)` reaches selects whose `@kind` matches. A kind names what a select is. A
  component built on `DSelect` sets it.
- `forIdentifier(identifier, setup)` reaches selects whose `@identifier` matches. An identifier
  names one place, written as `<surface>-<role>`.

Names match exactly. `@identifier` is also the menu's identifier, so selects that share one can't
be open together.

```js
import { trackedObject } from "@ember/reactive/collections";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

api.registerValueTransformer("d-select-extensions", ({ value: selects }) => {
  selects.forIdentifier("fruit-basket", (spec) => {
    // Setup runs once for each matching select, so each select gets its own state.
    const state = trackedObject({ seasonal: false });

    spec.content((options, { filter }) => {
      if (filter) {
        return options;
      }
      const toggle = selectOption(
        {
          id: "seasonal",
          name: i18n(state.seasonal ? "my_plugin.all" : "my_plugin.seasonal"),
        },
        {
          position: "sticky",
          onSelect(_record, control) {
            state.seasonal = !state.seasonal;
            control.reload({ immediate: true });
          },
        }
      );
      return [toggle, ...options];
    });

    spec.load((load) => (state.seasonal ? loadSeasonalFruit : load));
  });
});
```

`loadSeasonalFruit` follows the same contract as `@load`.

### Setup

- A matching setup runs once per select, when the select is created, as
  `setup(spec, { kind, identifier })`.
- Setups run from general to specific: `forAll`, then `forKind`, then `forIdentifier`, each in
  registration order. An identifier's extension therefore overrides a kind's.
- Setup only declares. It is synchronous. A setup that throws or returns a promise is reported and
  skipped.
- The registry is sealed once the transformer returns, so registering from inside a setup throws.
  Each `spec` is sealed when its setup ends, so a stored one throws when called later.
- Register at boot. A select never sees a registration made after it was created.

### The points

Each method on `spec` adds a step. Steps for the same point run in setup order.

| Method                 | Runs                                | Callback                                                                                  |
| ---------------------- | ----------------------------------- | ----------------------------------------------------------------------------------------- |
| `content(fn)`          | when the list is built              | `(options, ctx) => options`. Returns the next list.                                       |
| `optionAttributes(fn)` | for each option                     | `(attributes, ctx) => void`. Adds to `attributes.classes` and sets `attributes.title`.    |
| `config(fn)`           | when presentation is read           | `(current, ctx) => partial`. Returns overrides. A key set to `undefined` keeps its value. |
| `load(fn)`             | once per query, for `@load` selects | `(load, ctx) => load`. Must return a function.                                            |
| `change(fn)`           | on each selection change            | `(next, ctx)`. Call `next()` before returning to continue.                                |

**`content`** returns the next list. Change what an option does with `option.with(settings)`. A
returned record becomes an option with no settings. The list's size for `aria-setsize` and the
announced count follow the result.

**`optionAttributes`** adds classes and a `title` to an option's element. It can't change what
the option is or does. Its context adds `option`, `record`, `selected` and `disabled`.

**`config`** overrides presentation. The keys are `caretIcon`, `iconOnly`, `searchIcon`, `icon`,
`showCaret`, `clearMode`, `noneOption`, `ariaRequired`, `loadingStatus`, `disabled`, `markerIcon`
and `texts`,
plus the keys a component built on `DSelect` declares in `@kindConfig`. `current` holds the values
so far. Every key is last-wins except `disabled`, which can add a lock but never lift one, and
`texts`, which merges per entry. An unknown key warns in development and is ignored.

**`load`** receives the loader for a new query and returns the one to use. Remote work belongs
here rather than in an option's `onSelect`: a pending loader shows the loading state, its `signal`
cancels a superseded request, and a rejection shows the error state. A filter change starts a new
query. A mode switch without a filter change needs `control.reload()`.

**`change`** wraps `@onChange`. Call `next()` before returning to let the change through. Not
calling it vetoes the change. A `next()` called after the step returned does nothing and warns in
development.

### Contexts

Every step gets `kind`, `identifier`, `multiple` (whether the select holds several values), and
two namespaces of outside data:

- `kindContext` comes from `@kindContext`, the state of a component built on `DSelect`.
- `instanceContext` comes from `@instanceContext`, which a call site sets, such as the topic being
  edited.

Both default to a frozen empty object. `content`, `optionAttributes`, `load` and `change` also get
`config`, a frozen snapshot of the resolved config.

`content`, `optionAttributes` and `config` run while the list renders, so they must be pure. They
must not write tracked state or call the control. `load` runs outside render and may update its
own state. A step that reads tracked state runs again when it changes, so `content` can read
`control.pending` to show a loading option:

```js
selectOption(
  {
    id: "seasonal",
    name: control.pending
      ? i18n("my_plugin.loading")
      : i18n("my_plugin.seasonal"),
  },
  { disabled: control.pending, onSelect: toggleSeasonal }
);
```

### Errors

A failing setup or step is reported, and rethrown in tests. In production a failing setup is
skipped, `content` and `load` keep the previous value, `config` skips that result, and a failing
`change` step lets the change through unless it already called `next()`. An error thrown by your
`@onChange` is never treated as a broken extension.

### The control

`control` is the select's handle. Action options receive it as `onSelect(record, control)`, and
the `content`, `config`, `load` and `change` contexts carry it. It exposes:

- `value`, `filter`, and tracked `pending` (whether update work is running).
- `close()` closes the list.
- `select(entry)` sets a single value or adds one to a multi-select. A disabled option selects
  nothing, and an action option asserts.
- `selectMany(entries)` adds a batch with one `change` run and one `@onChange`. It skips disabled
  and action options and held values, and stops at `@maximum`. A batch that adds nothing changes
  nothing, but is announced.
- `deselect(entry)` removes a value. `clear()` clears the selection. Neither removes a locked
  value, or empties a single select whose `@clearMode` is `"never"`.
- `reload()` starts a new query, even with the same filter. `reload({ immediate: true })` shows the
  loading state at once, for a reload that switches what the list shows.
- `update(work)` runs work, synchronous or not, with a selection scope.

The scope has a `signal`, a `current` reader, and `select`, `selectMany`, `deselect` and `clear`.
Pass `scope.signal` to requests so the select can cancel them. A newer update, a selection made
any other way, opening the list again, an edit of the search, or the select going away supersedes
the scope and aborts its signal. Scope writes then do nothing.

```js
onSelect: (_record, control) => {
  const filter = control.filter;
  control.update(async (scope) => {
    control.close();
    const fruit = await suggestFruit(filter, { signal: scope.signal });
    if (fruit) {
      scope.select(fruit);
    }
  }).catch((error) => {
    if (error.name !== "AbortError") {
      popupAjaxError(error);
    }
  });
},
```

Read `control.filter` before the first `await`, so later typing doesn't change the request. Check
`scope.current` before reporting a result such as a toast. `update()` rejects when the work fails,
so catch the promise.

While async work runs, the trigger shows a loading state, and an empty search in a multi-select
or an open list says the selection is updating. Picks, removals and clears are announced. A batch
announces one message, such as "3 added, 2 not added: already selected". A batch that adds nothing
because every value was held says "All already selected".

### Parsing pastes

`@parsePaste(text, context)` receives the pasted text and `{ config, value }`. It runs when the
search of a multi-select is empty, on the typeahead input and the button variant's search field. A
single select, or a search that has text, leaves pastes to the browser. Return `null` or
`undefined` to paste the text as usual, or an array of records or options to add them with
`selectMany`. An empty array takes the paste and adds nothing.

The parser may return a promise. The paste then runs as an update (see `control.update`): the chips
show their loading state, and a pick, a removal, an edit of the search, reopening the list or
another paste cancels it. A cancelled paste is announced. Its answer is dropped when
`@loadContext` differs once it arrives, since the parser read the names under other rules. The
parser gets no abort signal, so it returns what to add and never writes the selection itself.

The parser decides which pasted names are valid, since it may name values the list hasn't loaded.
Leave out a value that can't be picked, or return it as an option with `disabled: true`. The chips
show the records the parser returns. The select also refuses a disabled option it has loaded, but
it doesn't look values up on its own.

Without `@parsePaste`, a multi-select parses pastes itself. Two or more `|`-separated names are
matched against the options the source knows, by value or by label ignoring case. A name with no
option is created where `@allowCreate` and `@createOption` allow it, and skipped otherwise. A
single name pastes as text.

## DSelectList

`DSelectList` is a search and a list that stay open, for a panel or for several independent
selects in one menu. It has no trigger, no popup and no mobile modal. Otherwise it shares
`DSelect`'s sources, creation, paste parsing, extensions, limits, grouping and held values.

It holds several values by default. With `@multiple={{false}}` it holds one, and shows it only by
its option, which stays marked as selected, like a group of radio buttons. Its search field is
then described as "Selected Apple". `@maximum` keeps its multi meaning, so a list that holds one
value at a time uses `@multiple={{false}}` rather than `@maximum={{1}}`.

The list scrolls within `--d-select-list-max-height` (default `20em`).

- Nothing takes focus on render. Tab visits the search field, then the footer controls, then the
  next control.
- The search field and its chips follow [the panel field](#the-panel-field-and-the-keyboard).
  PageUp and PageDown move by one window of rows.
- Escape clears the query. With no query it is left to the page, so a modal around the list closes
  on the next Escape. Inside a menu, the menu closes on Escape either way.
- The cursor enters the results while the search field has focus. A single list then returns to
  its held value.
- Only the focused list speaks result counts. Adds, removals and a single list's pick are always
  announced.

`:listHeader` sits between the search field and the results. With `:footer` it yields the list's
state:

- `state.filter` is the text in the search field now.
- `state.appliedFilter` is the search the visible results are for. While a new search loads, the
  previous results stay on screen and `appliedFilter` still names their search. Below `@minChars`
  it is empty, and `state.total` and `state.loadedCount` are 0.
- `state.pending` is true while results load, including the first page and the wait before a
  typed search is sent.
- `state.showingSkeleton` is true while placeholder rows stand in for the results: at once for the
  first page, after a search that found nothing, or while every loaded row is hidden and more
  load, and once a new search runs past the loading delay.

`DSelect` yields the same state, with a `close` action. `@texts` (`ariaLabel`,
`searchPlaceholder`), `@searchIcon`, `@id`, `@describedBy`, `@invalid` and `@disabled` apply to
the search input. The root is `.d-select.--list`.

## Hooks for tests and styling

These attributes are a stable contract:

- Options expose `data-value` (the record's value as a string) and `data-name` (its label). The
  none option has an empty value.
- The `.d-select` root exposes `data-value` and `data-name` as the held values and their labels,
  comma-separated, or empty strings when nothing is held.
- The root exposes a unique `data-select-id`. Its panel, `.d-select__panel`, carries the same value
  while it is open.

The panel renders outside the root, so styles on the root never reach it. Its overlay,
`.d-select__content`, carries a `--kind-<kind>` modifier when the select has a `@kind`. A select
that needs its own panel style passes `@contentClass`, which lands on the overlay and the mobile
modal.

## Testing

Tests drive a select through its helpers, not through its markup. QUnit tests and system specs
use the same names, so a test reads the same in both.

In QUnit, import the driver, `dSelect`, from `discourse/tests/helpers/ui-kit/select/d-select-helper`.
The checks, `assert.dSelect()`, need no import. Pass the driver to the checks, so the target is
written once:

```js
const select = dSelect.byIdentifier("my-select");
await select.selectByName("Bug");
assert.dSelect(select).hasValue("bug");
```

In system specs, build the page object with `PageObjects::Components::UiKit::DSelect.at(selector)`
or `.by_identifier(identifier)`.

A target can be a selector, an element or an identifier, and both helpers work on a
`DSelectList` too. A target that matches more than one select fails, so narrow it to the one the
test means. `byIdentifier` and `by_identifier` accept a `within` scope for that:
`dSelect.byIdentifier("my-select", { within: ".my-form" })`, `by_identifier("my-select", within: ".my-form")`.

| Task                                  | QUnit driver                                                                                                                                                                                         | System spec                                                                                                                                                                                     |
| ------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Open, close, clear, focus             | `open()`, `close()`, `clear()`, `focus()`                                                                                                                                                            | `open`, `close`, `clear`, `focus`                                                                                                                                                               |
| Type in or paste into the search      | `search(text)`, `paste(text)`                                                                                                                                                                        | `search(text)`, `paste(text)`                                                                                                                                                                   |
| Pick by value, label, text or place   | `select(value)`, `selectByName(name)`, `selectByText(text)`, `selectByIndex(index)`                                                                                                                  | `select(value)`, `select_by_name(name)`, `select_by_text(text)`, `select_by_index(index)`                                                                                                       |
| Pick the none or create row           | `selectNone()`, `selectCreate(text)`                                                                                                                                                                 | `select_none`, `select_create(text)`                                                                                                                                                            |
| Remove a held value                   | `remove(value)`, `removeByName(name)`                                                                                                                                                                | `remove(value)`, `remove_by_name(name)`                                                                                                                                                         |
| Press keys in the select              | `press(key)`                                                                                                                                                                                         | `press(*keys)`                                                                                                                                                                                  |
| Read the held value and name          | `value()`, `name()`                                                                                                                                                                                  | `value`, `name`                                                                                                                                                                                 |
| Read the typed text and shown text    | `query()`, `placeholder()`, `accessibleName()`                                                                                                                                                       | `query`, `placeholder`, `accessible_name`                                                                                                                                                       |
| Read the listed rows and the chips    | `options()`, `option(value)`, `chips()`                                                                                                                                                              | `options`, `option(value)`, `chips`                                                                                                                                                             |
| Read a message                        | `message(kind)`                                                                                                                                                                                      | `message(kind)`                                                                                                                                                                                 |
| Read the group headers                | `groupHeaders()`                                                                                                                                                                                     | `group_headers`                                                                                                                                                                                 |
| Wait for a load, an update or a close | `waitForMessage(kind)`, `waitForLoadingList()`, `waitForPendingUpdate()`, `waitForClose()`                                                                                                           | the checks wait                                                                                                                                                                                 |
| Reach an element for a raw check      | `root()`, `combobox()`, `searchField()`, `listbox()`, `labelElement()`, `optionElement(value)`, `optionElements()`, `createOptionElement()`, `optionDescriptionElement(value)`, `chipElement(value)` | `root`, `combobox`, `search_field`, `listbox`, `label_element`, `option_element(value)`, `option_elements`, `create_option_element`, `option_description_element(value)`, `chip_element(value)` |
| Reach a part of the open list         | `panelElement()`, `listHeaderElement()`, `footerElement()`                                                                                                                                           | `panel_element`, `list_header_element`, `footer_element`                                                                                                                                        |
| Reach an icon for a raw check         | `caretElement()`, `iconElement()`, `optionIconElement(value)`                                                                                                                                        | `caret_element`, `icon_element`, `option_icon_element(value)`                                                                                                                                   |

| Check                        | `assert.dSelect()`                                                                                                                      | System spec                                                                                                                                                       |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| The held selection           | `hasValue`, `hasName`, `hasLabel`, `hasNoSelection`                                                                                     | `have_value`, `have_name`, `have_label`, `have_no_selection`                                                                                                      |
| Shown text                   | `hasPlaceholder`, `hasAccessibleName`                                                                                                   | `have_placeholder`, `have_accessible_name`                                                                                                                        |
| Open, closed, disabled       | `isOpen`, `isClosed`, `isDisabled`, `isEnabled`                                                                                         | `be_open`, `be_closed`, `be_disabled`, `be_enabled`                                                                                                               |
| Single or multiple           | `isSingle`, `isMultiple`                                                                                                                | `be_single`, `be_multiple`                                                                                                                                        |
| The trigger                  | `hasCaret(icon)`, `hasNoCaret`, `hasIcon(icon)`, `hasNoIcon`, `hasCaption(text)`, `hasNoCaption`                                        | `have_caret(icon)`, `have_no_caret`, `have_icon(icon)`, `have_no_icon`, `have_caption(text)`, `have_no_caption`                                                   |
| The clear button             | `hasClear`, `hasNoClear`                                                                                                                | `have_clear`, `have_no_clear`                                                                                                                                     |
| The held chips               | `hasChips(values)`, `hasChipNames(names)`, `hasChip`, `hasNoChip`, `hasChipName`, `hasNoChipName`, `hasLockedValue`, `hasNoLockedValue` | `have_chips(*values)`, `have_chip_names(*names)`, `have_chip`, `have_no_chip`, `have_chip_name`, `have_no_chip_name`, `have_locked_value`, `have_no_locked_value` |
| The hidden chip count        | `hasMoreChips(text)`, `hasNoMoreChips`                                                                                                  | `have_more_chips(text)`, `have_no_more_chips`                                                                                                                     |
| The search field             | `hasSearchField`, `hasNoSearchField`                                                                                                    | `have_search_field`, `have_no_search_field`                                                                                                                       |
| The listbox                  | `hasListbox`, `hasNoListbox`                                                                                                            | `have_listbox`, `have_no_listbox`                                                                                                                                 |
| A listed row                 | `hasOption`, `hasNoOption`, `hasOptionName`, `hasNoOptionName`                                                                          | `have_option`, `have_no_option`, `have_option_name`, `have_no_option_name`                                                                                        |
| A row's state                | `hasSelectedOption`, `hasSelectedOptionName`, `hasDisabledOption`, `hasActiveOption`, and `hasNo` forms of the first three              | `have_selected_option`, `have_selected_option_name`, `have_disabled_option`, `have_active_option`, and their `have_no_` forms                                     |
| A row's description          | `hasOptionDescription(value, text)`, `hasNoOptionDescription(value)`                                                                    | `have_option_description(value, text)`, `have_no_option_description(value)`                                                                                       |
| A row's icon                 | `hasOptionIcon(value, icon)`, `hasNoOptionIcon(value)`                                                                                  | `have_option_icon(value, icon)`, `have_no_option_icon(value)`                                                                                                     |
| The whole list, in order     | `hasOptions(values)`, `hasOptionLabels(labels)`, `hasOptionNames(names)`                                                                | `have_options(*values)`, `have_option_labels(*labels)`, `have_option_names(*names)`                                                                               |
| The none and create rows     | `hasNoneOption(label)`, `hasNoNoneOption`, `hasCreateOption(text)`, `hasNoCreateOption`                                                 | `have_none_option(label)`, `have_no_none_option`, `have_create_option(text)`, `have_no_create_option`                                                             |
| Messages                     | `hasMessage(kind, text)`, `hasNoMessage(kind)`                                                                                          | `have_message(kind, text)`, `have_no_message(kind)`                                                                                                               |
| Loading and updates          | `hasLoadingList`, `hasNoLoadingList`, `hasPendingUpdate`, `hasNoPendingUpdate`                                                          | `have_loading_list`, `have_no_loading_list`, `have_pending_update`, `have_no_pending_update`                                                                      |
| Group headers                | `hasGroupHeaders(texts)`, `hasNoGroupHeaders`                                                                                           | `have_group_headers(*texts)`, `have_no_group_headers`                                                                                                             |
| The list's header and footer | `hasListHeader`, `hasNoListHeader`, `hasFooter`, `hasNoFooter`                                                                          | `have_list_header`, `have_no_list_header`, `have_footer`, `have_no_footer`                                                                                        |
| Dividers                     | `hasDividerBefore`, `hasDividerAfter`, `hasDividersBefore(values)`, `hasNoDividers`, and `hasNo` forms of the first two                 | `have_divider_before`, `have_divider_after`, `have_dividers_before(*values)`, `have_no_dividers`, and `have_no_` forms of the first three                         |

Each check means the same in both layers. A check for something that is there or not, such as a
row or the clear button, has a negative form in both. A check that states a whole value, such as
the held value, the label or the whole list, has its negative form only in system specs, where a
negated matcher would wait out the timeout. In QUnit, check for the value you expect.
`hasLabel` and `have_label` fail on a multi-select, which holds chips instead of one label.
`hasOptionLabels` compares the text each row shows, and `hasOptionNames` the name it carries,
which leaves out what a custom row adds around it.

In QUnit, each check returns the checker, so checks on one select can chain:
`assert.dSelect(select).hasValue(1).hasNoClear()`. Chain them when the chain fits on one line;
a longer chain takes more lines than separate checks.

An icon is checked by its name, such as `globe`. The trigger's icon is the select's own `@icon`, or
else the held option's icon or glyph. A glyph counts by the icon inside it, and an image glyph has
no name. `option(value)` also reads a row's `icon`, and the icon that marks a held row as
`markerIcon` (`marker_icon` in system specs). `hasCaret` without an icon only looks for the
caret. The hidden chip count is checked as it reads, such as `+2`.

The label of the none row and the text of the create row are optional. Without them, the check
only looks for the row. A locked value's chip is marked locked, and its remove control can't be
pressed. `hasLockedValue` and `have_locked_value` check both. `remove`, `removeByName` and
`remove_by_name` fail on a locked value instead of pressing a control a user can't press.

Actions open the select when they need its list, so `select` and `remove` work on a closed one.
`search` and `paste` type into a closed typeahead without clicking it, and open a select whose
search field is in its list first. Checks and reads of the rows need an open select and fail on a
closed one, so open it first. A negative check can't pass because the list is closed.

The open list shows a message for an empty result, a limit, a hint, an error or a load. Its kind
is one of `empty`, `limit`, `minChars`, `typeHint`, `moreResults`, `error` and `loading`, written
`:min_chars`, `:type_hint` and `:more_results` in system specs. The text is optional in
`hasMessage`, and an error's text leaves out its retry button. A message that shows while a load
is pending can't be checked after the select settles, because settling waits for the load. In
QUnit, `waitForMessage` waits for it instead.

While the results load, placeholder rows stand in for them, which `hasLoadingList` checks. While
an update from `control.update` runs, the trigger shows a spinner in place of its caret, which
`hasPendingUpdate` checks. A list shows no spinner, so the update checks fail there. Settling waits
for the load or the update. In QUnit, start it without awaiting it, then wait with
`waitForLoadingList` or `waitForPendingUpdate`.

A divider only sits between two rows. `hasDividerBefore` and `hasDividerAfter` check one side of
a row, and fail for a row that isn't listed. `hasDividersBefore` names the row below each divider,
in order, so it also says there are no others. Group headers are checked and read by the text they
show, which a `:groupHeader` block can change.

In QUnit, `search` and `paste` wait for the select to settle. To check what it shows before it
answers, pass `{ settle: false }`: the text goes into a search field that is already there, and
the promise resolves once the select has rendered, without waiting for its timers or requests.
The text goes in before the call returns, so a check made before awaiting sees what the select did
at once. `paste` resolves with its event, and `defaultPrevented` on it says whether the select
took the paste. Say at the call why the test must not settle. System specs need no such option,
because they never wait for the app to settle.

A windowed list mounts only the rows in view. In QUnit, where lists render every row unless a
test turns windowing on, a check that needs every row (an absence, the whole list, a divider or a
group header) fails on a windowed list until a search narrows it. In system specs, `have_options`,
`have_option_labels` and the divider and group header checks scroll through the list instead.

For a check the helpers don't cover, such as an ARIA attribute, focus or a row's own markup, pass
one of those elements to `assert.dom()` or to a Capybara matcher. `root` is the select's outer
element. `combobox` is the element with the combobox role, for checks on what assistive technology
reaches, such as its ARIA attributes or focus. `searchField` is the field a search types into, for
its value or for raw input events. On a typeahead the two are the same input; on a button select
or a list they are not. `labelElement` shows the held label: a typeahead's input, or the trigger's
value or placeholder. Like `hasLabel`, it fails on a multi-select. `optionElement` is one listed
row and `optionElements` all of them, in order. `createOptionElement` is the row that creates a
value from the search, found by its kind, since a recipe may give the created value its own key.
`optionDescriptionElement` is a row's description, and `chipElement` one held chip. The icon reads
return the caret, the trigger's icon or one row's icon, for a check on its turn, size or image.
`panelElement` is the open list, or a list itself. `listHeaderElement` and `footerElement` hold
what the call site gives the `:listHeader` and `:footer` blocks. Each fails when its element is
missing.

Reads return what is on the page now, without waiting, so check through the assertions and
matchers. In a system spec, write the negative form (`to have_no_option`, `to be_closed`), never
`not_to have_option`: the negated form waits the whole Capybara timeout before it passes.

A lint rule stops tests outside the select's own suites from naming the class of any select part.
In a test that uses these helpers, it also stops lookups by the option role. Reach the part through
the helpers instead, and measure it through an element read. A test with no read for the part it
needs, such as one that reads the stylesheets, can turn the rule off for that line and say why.

System specs and page objects have the same rule as the RuboCop cop
`Discourse/UiKit/NoDSelectMarkupInSpecs`. They reach a select through
`PageObjects::Components::UiKit::DSelect`, and only that page object names the select's markup.
