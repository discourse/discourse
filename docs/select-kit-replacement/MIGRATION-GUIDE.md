# Third-party migration guide (notes)

Notes for the guide published on Meta for plugin and theme developers (PHASE-5, "Third-party
migration guide"). Each entry records what changed, who is affected, how to migrate and what
behaves differently, so the guide can be written from here when the time comes.

## `DTimeInput` is deprecated

Shipped by a standalone PR on `main` (not this branch).

- **Deprecation:** id `discourse.d-time-input`, since `2026.11.0`, reported when a `DTimeInput`
  is created. It keeps working unchanged; no removal date is set.
- **Core's replacement:** `DDateTimeInput` renders a native `<input class="time-input"
  type="time">` instead of `DTimeInput`. Core's other time fields (bookmarks, topic timers, local
  dates, FormKit's calendar control) already used the native input.

### Who is affected

- Code that renders `<DTimeInput>` (`discourse/ui-kit/d-time-input`, or the older
  `discourse/components/time-input` path).
- Classes that extend `DTimeInput`.
- Classes that extend `DDateTimeInput` and rely on its template: the time field is now
  `input.time-input`, not a select-kit `.d-time-input`. Its `date`, `hours`, `minutes`,
  `relativeDate` getters and `onChangeTime` action are unchanged.
- Styles that target `.d-date-time-input .d-time-input` or its `.select-kit-header`.
- Tests that pick a time through select-kit (`selectKit(".d-time-input")`). Use
  `fillIn(".time-input", "14:45")` instead.

### Migrating

The native input's value is the time as `"HH:mm"` in 24-hour form.

| `DTimeInput` argument | Native input |
|---|---|
| `@date` | `value` set to `date.format("HH:mm")` |
| `@hours`, `@minutes` | `value` set to the two, zero-padded, as `"HH:mm"` |
| `@onChange({ hours, minutes })` | the `input` event; split its `"HH:mm"` value into hours and minutes |
| `@relativeDate` | `min` set to the relative time as `"HH:mm"` when both fall on the same day |

```gjs
import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import withEventValue from "discourse/helpers/with-event-value";

export default class MyTimeField extends Component {
  get time() {
    return this.args.date?.format("HH:mm");
  }

  @action
  onInputTime(value) {
    if (!value) {
      return;
    }
    const [hours, minutes] = value.split(":").map(Number);
    this.args.onChange({ hours, minutes });
  }

  <template>
    <input
      type="time"
      value={{this.time}}
      {{on "input" (withEventValue this.onInputTime)}}
    />
  </template>
}
```

### What behaves differently

- **No quarter-hour list.** Any minute can be typed. `step="900"` (as FormKit's calendar control
  uses) hints at 15-minute steps.
- **No duration hints** on an end time (the "30 min" and "1h 30 min" labels `@relativeDate`
  added).
- **12 or 24-hour display follows the user's device**, not the Discourse locale. The value is
  always 24-hour `"HH:mm"`.
- **Emptying the field** gives an empty value. `DDateTimeInput` ignores it and keeps the time, as
  `DTimeInput` could not be emptied.

## `DFutureDateInput` renders `DSelect` behind the flag

Shipped on this branch, behind `enable_new_select_controls`.

- **What changed:** with the flag on, `DFutureDateInput` (and the old
  `discourse/components/future-date-input` path) renders its shortcut list as a typeahead `DSelect`
  instead of `FutureDateInputSelector`. Its arguments and the value it emits are unchanged, apart
  from clearing (below). It takes a new `@ariaLabel` to name the select where no `@label` is
  shown.
- **`FORMAT`** now lives in `discourse/lib/time-shortcut`. The old
  `discourse/select-kit/components/future-date-input-selector` module still re-exports it.

### Who is affected

- Styles that target `.future-date-input-selector`, `.future-date-input-selector-header`,
  `-row`, `-icons` or `-datetime`. With the flag on, the select is `.future-date-input__select`
  (a `.d-select` with `@identifier="future-date-input"`, which its list carries as
  `data-identifier`); rows are the select's own `[role="option"]` rows with their icon drawn as
  `.d-select__option-icon`, and the trigger's date is `.future-date-input__selection-date`.
- Tests that open it through select-kit (`selectKit(".future-date-input-selector")`,
  `.future-date-input-selector-header`). Use the `DSelect` test helper on
  `.future-date-input .d-select`.
- Code that renders `FutureDateInputSelector` directly. It keeps working with the flag off and goes
  away with select-kit.

### What behaves differently

- **Clearing** empties the caller's date: `@onChangeInput` receives `null`. The old header had no
  clear button, so `@clearable` had no effect before.
- **The list can be searched.** Typing matches a shortcut's name or its date.
- **Each row's date** is the option's description. It sits beside the name when the row has room
  and wraps under it when it doesn't.

## FormKit select: yielded options are deprecated

Shipped on this branch. The deprecation fires whatever `enable_new_select_controls` says.

- **Deprecation:** id `discourse.legacy-select.form-kit-option-yield`, since `2026.12`, reported when a
  `@type="select"` control receives a block. It logs to the console; it doesn't notify admins yet. Yielded options
  keep rendering a native `<select>` until a later release removes them; no date is set.
- **What changed:** a select field takes its options as data, with `@options` (or a curried
  recipe in `@recipe`), and stores each option's own value. With the flag on it renders
  `DSelect`; with it off, a plain list keeps a native `<select>`, or select-kit's `MultiSelect`
  for `@multiple`.

### Who is affected

- Code that yields options to a select field, as `<select.Option>` (including through the legacy
  `field.Select` yield) or as raw `<option>` elements.
- Code that reads a select field's value and expects a string: a numeric id or a boolean is now
  stored as the option's own value.
- Styles that target `.form-kit__control-select` as a `<select>`. With the flag on it is also the
  `DSelect` root (a `div`); scope element rules with `select.form-kit__control-select` or
  `:where(select)`.
- Tests that drive the field through its `<select>` (`fillIn`, `select option`). Use the FormKit
  helpers (`formKit().field(name).select(value)`, `field.select(value)` in system specs), which
  pick by value whichever control renders the field.

### Migrating

Move each option into a record and pass the list as `@options`. `@valueField` and `@labelField`
default to `"id"` and `"name"`. Pick `@variant="static"` for a fixed list of fewer than 10.

```hbs
{{! Before }}
<field.Control as |select|>
  {{#each this.levels as |level|}}
    <select.Option @value={{level.id}}>{{level.name}}</select.Option>
  {{/each}}
</field.Control>

{{! After }}
<field.Control @options={{this.levels}} @variant="static" />
```

A list of strings needs records: map it to `{ id: value, name: label }`. Options yielded with a
label built from a translation key get the translated label in the record. Several values use
`@multiple={{true}}` on the control.

### What behaves differently

- **Value types.** A pick stores the option's own value, so `1` stays a number and `true` a
  boolean. A converter in the field's `@onSet` that parsed the string back (for example
  `value === "true"`) now turns `true` into `false`; remove it.
- **Multiple fields** store an array of the options' own values, `[]` once emptied, and offer no
  none option.
- **Multiple fields are wider** with the flag on: up to `--form-kit-max-input`, unless the field is
  `@format="full"`. Remove a width of your own that only made room for chips.
- **With the flag on** the field is a `DSelect`: a typeahead unless `@variant` says otherwise,
  38px tall like every other `DSelect` field.

## `DNativeSelect` is deprecated behind the flag

Shipped on this branch.

- **Deprecation:** id `discourse.legacy-select.native-select`, since `2026.12.0`, reported once per
  plugin or theme after a `DNativeSelect` renders while `enable_new_select_controls` is on. It
  logs to the console; it doesn't notify admins yet. Core renders `DSelect` instead while the
  flag is on, so the warning only reaches third-party code. It keeps working; no removal date is
  set.
- **Imports:** the `discourse/ui-kit-imports` lint rule already rewrites the older
  `discourse/ui-kit/d-select` and `discourse/components/d-select` paths to
  `discourse/ui-kit/d-native-select`. A rule against that path itself waits until core stops
  importing it.

### Who is affected

- Code that renders `<DNativeSelect>`, through any of the three paths. The older paths are
  easy to mistake for `DSelect`, which lives at `discourse/ui-kit/select/d-select`.
- Classes that extend `DNativeSelect`.
- Styles that target `.d-native-select` on core pages: with the flag on, those selects are
  `.d-select` roots.
- Tests that drive core's selects through their `<select>` (`select`, `fillIn`, the
  `PageObjects::Components::DNativeSelect` page object). Use `dSelect(selector)` in QUnit and
  `PageObjects::Components::UiKit::DSelect.at(selector)` in system specs.

### Migrating

Move each option into a record and pass the list as `@options`. `@valueField` and `@labelField`
default to `"id"` and `"name"`. Name the select with `@texts.ariaLabel` or `@ariaLabelledBy`.

```hbs
{{! Before }}
<DNativeSelect @onChange={{this.setPeriod}} @value={{this.period}} as |select|>
  {{#each this.periods as |period|}}
    <select.Option @value={{period.id}}>{{period.name}}</select.Option>
  {{/each}}
</DNativeSelect>

{{! After }}
<DSelect
  @clearMode="never"
  @onChange={{this.setPeriod}}
  @options={{this.periods}}
  @texts={{hash ariaLabel=(i18n "my_plugin.period")}}
  @value={{this.period}}
  @variant="static"
/>
```

### What behaves differently

- **Value types.** `DNativeSelect` reports a string. `DSelect` reports the option's own value, so
  a numeric id stays a number.
- **None.** `DNativeSelect` lists a none row unless `@includeNone={{false}}`. `DSelect` lists one
  only with `@noneOption={{true}}`, for a none that names a real choice such as "All" or "Site
  default". A none that only says nothing is chosen becomes the placeholder, with
  `@clearMode="button"`; pass `@clearMode="never"` when the value can't be cleared.
- **Variant.** `DSelect` is a typeahead by default. Pass `@variant="static"` for a fixed list of
  fewer than 10; keep the typeahead for longer lists and lists built from the site's data.
- **Width.** A static `DSelect` sizes to the picked label, where a native select keeps its
  longest option's width. Give it a width or a minimum width where a row must not shift. The
  "Width" section of the selects guide (`34-select.md`) has the widths core uses.
- **New values.** With `@allowCreate` the open list starts with "Search or add a new one", and the
  row for a typed value reads Add “…” beside a plus icon. The `typeHint` and `createOption` texts
  change them.

## `NotificationsTracking` renders `DSelect` behind the flag

With `enable_new_select_controls` on, the notification level pickers of topics, categories, tags,
group messages and chat threads are a `DSelect` instead of a `DMenu` of buttons. The component, its
arguments and `onChange` stay the same. The `DSelectNotificationLevel` recipe draws them
(`frontend/discourse/app/ui-kit/select/recipes/notification-levels`).

### What keeps working

- On the trigger: `.notifications-tracking-trigger`, `.notifications-tracking-trigger-btn`, the
  context's class (`.topic-notifications-tracking` and the others), `data-level-id`,
  `data-level-name` and `title`.
- On the list: `.notifications-tracking-content`.
- The `notifications-tracking-description` transformer.

### What changes

- The trigger is no longer a `.btn`. Style it through the classes above.
- The rows are options. `.notifications-tracking-btn`, its `__icons`, `__texts`, `__label` and
  `__description` elements and its `-selected` class are gone. Use `.d-select__option`,
  `.d-select__option-icon`, `.d-select__option-description` and `.--selected` under
  `.d-select__content.--kind-select-notification-level`. A row's level is its `data-value`.
- The `notifications-tracking-icons` outlet isn't rendered. Use `api.replaceIcon` on the level's
  icon, or a content step with an `icon` setting.
