# Phase 4 — Menus, generic selects and native selects (waves 3 and 4)

**Goal:** the menu-shaped controls land on the right primitive, and the high-volume generic and
native selects join the flag.

See [`ROLLOUT.md`](ROLLOUT.md), *DMenu or DSelect* and *Waves*. Re-sequenced 2026-10-14.

## Tasks

### Wave 3: menu-shaped value selects and action menus

- ☐ **DSelect:** the group dropdown, and value-type `DropdownSelectBox` uses (composer
  translation selector, sidebar edit filter). The notification-level family is ported last, as a
  recipe inside `NotificationsTracking` (decided 2026-12-01, see `ROLLOUT.md`); group settings'
  `NotificationsButton` moves to it in #47107.
  - ☑ Group dropdown (`components/group-navigation.gjs`). The call site configures
    `DSelectGroup` and navigates on a pick, as the breadcrumbs do with the category filter; the
    styleguide's group nav pills example still renders the old one. Seven theme and plugin
    stylesheets restyle `.select-kit.combo-box.group-dropdown`, and one customer plugin records
    analytics on clicks on its `.select-kit-row`, which needs a customer port.
  - ☑ Composer translation selector (`components/composer-container.gjs`). A plain `DSelect`
    at the call site, with no recipe. It can't be emptied (`@clearMode="never"`), because
    emptying it blanked the typed translation; the old control's "Select translation" row did
    the same. The system specs
    still drive the old control, since they run with the new controls off.
  - ☑ Sidebar edit filter (`components/sidebar/edit-navigation-menu/modal.gjs`). A static
    `DSelect` at the call site that can't be emptied, because "All" is its empty state, and
    named "Show".
    The system specs still drive the old control through the modal's page object.
- ☐ **DMenu:** the 10 `DropdownSelectBox` subclasses, user deletion, reviewable bundled actions,
  category and tag admin dropdowns, bulk-select bookmarks, and the admin "New bot" button
  (`admin/components/admin-new-bot-button.gjs`, added on `main` in #45212 and found 2026-11-24).
  Callbacks registered on their `modifySelectKit` identifiers keep running. (composer-actions is
  excluded; it is replaced independently by `composer-actions-new`.)
- ☐ **Value pickers built on `DMenu`** (audited 2026-11-11, core and bundled plugins). Their
  trigger shows the current value and their rows choose among values, so the guideline points
  them at `DSelect`. Each one is decided on its own, and one we keep on `DMenu` is checked off
  with the reason. Already tracked elsewhere: the access control permission menu and the DSA
  rule field (PHASE-3), notification tracking (the open decision in `ROLLOUT.md`), and
  `DMultiSelect` (PHASE-1).
  - Core:
    - ☐ Revision visibility (`components/modal/history/visibility-menu.gjs`) moves with the
      notification-level family, last (decided 2026-12-01). The trigger shows
      the current visibility, and a pick saves it on the server at once (`modal/history.gjs`,
      `changeVisibility`). Its list leaves out the current value, which a `DSelect` would keep,
      and it ends with "Delete revision" after a divider when the viewer can delete.
    - ☐ Pinned options (`components/pinned-options.gjs`) moves with the notification-level
      family, last (decided 2026-12-01). The trigger shows "Pinned" or "Unpinned" and the menu offers both, with
      descriptions. A pick sets the user's own pin state for the topic
      (`TopicUser.cleared_pinned_at`, through `Topic#clear_pin_for` and `#re_pin_for`), so it
      belongs with the topic's notification level.
    - ☑ Color mode (`components/interface-color-selector.gjs`). A static `DSelect` that can't be
      emptied, named "Color mode", showing only the current mode's icon, with a check on the
      current one. It is named by the picked mode's label; the old name read "[missing %{mode}
      value]" until a mode was picked. In the sidebar footer and the header it takes the flat
      look of the buttons beside it. It keeps its identifier, so the `-trigger` and `-content`
      classes and the trigger's `-expanded` state still match. Customer themes that style the
      old rows as `.interface-color-selector-content .btn` need a migration note before the flag
      defaults on.
    - ☑ Language switcher (`components/language-switcher.gjs`). A static `DSelect` that can't
      be emptied, named "Language". The trigger shows the current language's code, as before,
      and gives screen readers its full name instead, so they don't read "EN". The list checks
      the current language. A pick saves the user's locale (a cookie when signed out) and
      reloads the page. It keeps its identifier, so `.language-switcher-trigger` and
      `.language-switcher__locale` still match. Outside repositories: one official theme and two
      customer themes style those two classes; the official theme's spec also opens the menu and
      looks for `.language-switcher-content [data-menu-option-id]`, which needs a change before
      the flag defaults on. `discourse-multilingual`, the translator plugin and three customer
      themes ship their own switchers and don't touch this one.
    - ☑ Nested replies sort (`components/nested/sort-selector.gjs`). A static `DSelect` named
      by the visible "Sort by" label and styled as the flat button it replaces. The system
      specs still drive the old menu through the nested view's page object.
    - ☑ Emoji skin tone (`components/emoji-picker/diversity-menu.gjs`). A static `DSelect` that
      can't be emptied, named "Skin tone", showing the clap in the current tone. The rows show
      each tone's clap and its name, from the tone strings translated since 2017 but unused until
      now; the old control read "clap:t3". "No skin tone" is stored as 1, the store's default,
      rather than `null`. On a phone the list opens as a sheet over the picker's own modal.
      Escape inside it used to close the emoji picker too, because every open float closed on
      the same Escape; float-kit now closes only the newest one, which also makes the chat
      sidebar's filter and sort submenus close one level at a time. The old rows' classes
      (`.emoji-picker__diversity-menu`, `.emoji-picker__diversity-item`, `data-level`) are gone,
      which matters to themes and to tests that click them.
    - ☑ Design wizard body and heading fonts (`components/design-wizard/fonts-section.gjs`). Two
      required `DSelectFont` typeaheads (`@clearMode="never"` and `@ariaRequired`) named by their
      captions. The wizard's fonts are keyed by `key` and listed popular first, so the recipe gained
      `@valueField` and `@sortByName`. The panel renders outside the wizard, so `DSelect` gained
      `@contentClass` to give it the wizard's colors and stacking.
    - ☑ Messages inbox (`components/user-nav/messages-dropdown.gjs`). A static `DSelect` that
      can't be emptied, named "Inboxes", with a check on the current inbox. A pick opens that
      inbox. New and unread messages show as a dot, or as a count when the user shows counts,
      and screen readers hear them in words. Rows added through the plugin API are listed. It
      keeps its identifier, so `.messages-dropdown-trigger` and `-content` still match; the old
      rows' `.dropdown-menu__item .btn` classes are gone. Outside repositories style only
      select-kit's `.user-nav-messages-dropdown`, which main's `DMenu` already dropped (`rg -uu`,
      checked 2026-12-01).
    - ☑ Mobile navigation dropdown (`components/navigation-bar.gjs`) stays on `DMenu` (decided
      2026-12-01). Its rows are links, with `aria-current="page"` on the current view, which is
      the disclosure pattern for site navigation; as listbox options they would lose link
      semantics and opening in a new tab. The `extra-nav-item` outlet after the rows renders
      links, toggles and whole components from plugins and themes (five outside repositories,
      among them activity-pub, the kanban theme and topic excerpts; `rg -uu`, checked
      2026-12-01), none of which a listbox can hold.
    - ☑ Filter controls sort (`ui-kit/d-filter-controls.gts`). A static `DSelect` named "Sort by",
      with the sort icon, and only the icon below `sm`. Only the admin Upcoming changes page passes
      sort options today. An icon-only static trigger now says its value, and `@resettableTracked`
      no longer writes on read, which crashed a select whose value a modifier had read.
    - ☑ Composer toolbar popup menus (`components/toolbar-popup-menu-options.gjs`), decided
      2026-11-27. The component draws every toolbar button with a `popupMenu`, commands included
      (the "+" options menu), and customer plugins add their own.
      - ☑ Post language (`instance-initializers/post-language-selector.js`). A toolbar
        `popupMenu` may now declare `value`, the name of the option it holds; such a menu is
        drawn as a static `DSelect` (`components/toolbar-popup-select.gjs`), and the others stay
        menus. It is named "Post language" and says the post's language (the old button said
        only "Post language"), shows the language code beside its icon, lists the languages under
        "This post is in…" with a check on the current one, and "Not set" is an ordinary option.
        It keeps the toolbar's look and arrow-key order: the toolbar's roving helper now stops on
        a combobox. Opening it still runs the button's action, so plugins listening for
        `d-editor:toolbar-button-clicked` hear it. The system spec drives the old menu.
      - ☑ Text sizes and Lists stay on `DMenu`. Their rows are formatting commands on the text at
        the cursor, shown with their shortcuts, and the list rows toggle (picking the current
        list type removes it), so they aren't value pickers. Their rows don't say which one is
        active; that is a separate fix (`menuitemradio` with `aria-checked`).
    - ◐ FormKit's `menu` control (`form-kit/components/fk/control/menu.gjs`). A form value
      picker: the trigger shows the selection and nothing saves until submit. The DSA form's
      flag-off branch, the styleguide and the control's tests also use it. The control itself
      joins the FormKit `select` decision in wave 4. No outside repository uses `@type="menu"`.
      - ☑ Badge grouping (`admin/components/admin-badges-show.gjs`), its one live use. Ported
        like the DSA form: a `@type="custom"` field holding a static `DSelect` that can't be
        emptied. It is named by the field's "Group" label, and the list checks the badge's
        grouping, which the old menu never marked. The system specs still drive the old menu.
    - ☑ Admin dashboard date range (`admin/components/dashboard/date-range.gjs`). Stays on
      `DMenu`: its panel is a small form that ends with Cancel and Apply buttons, so nothing is
      picked until Apply, and a listbox that commits on each pick doesn't fit it.
    - ☑ Grid pickers stay. `ui-kit/d-icon-grid-picker` is already its own listbox (options with
      `aria-selected`, arrow keys in two directions over 12 columns, search and favorites);
      `DSelect` has no grid layout. The emoji picker (`components/emoji-picker/`) has sections
      and a skin tone select, and its cells are `role="button"`, so it has no listbox semantics
      at all. That is a gap of its own, not a `DSelect` port.
  - Plugins:
    - ☐ chat: the channel list filter and sort submenus (`chat-channel-list-filter-menu.gjs`,
      `chat-channel-list-sort-choice.gjs`), a channel's notification level
      (`chat-channel-sidebar-context-notification-submenu.gjs`) and the search sort
      (`chat-search.gjs`).
      - ☐ Filter and sort, last. Their rows in the channel list's menu show the current filter
        and sort, saved per user, so they fit `DSelect`. They already use `@contentRole="menu"`
        with `menuitemradio` rows and `aria-checked`, so porting them gains the least. `"menu"`
        is outside `FloatContentRole`; the `.gjs` files skip the type check, and its runtime
        effect is unchecked.
      - ☐ Notification level moves with the notification-level family, last (decided
        2026-12-01). Its row in the channel's
        context menu has a fixed label ("Notification settings"), and the submenu marks the
        level with a `-selected` class. A pick saves at once. The mute submenu next to it lists
        durations to mute for, which are commands, so it stays on `DMenu`.
      - ☑ Search sort. A static `DSelect` that can't be emptied, named "Sort by", showing the
        current sort with the filter controls' sort icon, and a check on the current one. The old
        button was named only by the current sort, "Relevance". No spec or theme targets the old
        menu, so it takes a BEM class, `chat-search__sort`.
    - ☑ discourse-ai: the gist toggle (`ai-gist-toggle.gjs`) and the agent list layout
      (`ai-agent-list-editor.gjs`).
      - ☑ Gist toggle. A static `DSelect` that can't be emptied, named "Layout", showing only the
        current layout's icon, with a check on the current one. It keeps the
        `topic-list-layout-trigger` class that themes hide it by. A third-party theme hides it with
        the old float-kit trigger classes too, so its author needs a migration note before the flag
        defaults on.
      - ☑ Agent list layout. The same pattern, offered only on medium and wider screens as before.
        It opens at `bottom-end`: as the row's last control, the default placement had no room and
        flipped above, as the old menu did. No other repository targets the old menu, so it takes a
        BEM class, `ai-agent-list-editor__layout`.
    - ☑ discourse-events: the "Going" menu (`discourse-post-event/status.gjs`). Stays on
      `DComboButton` and `DMenu`. Its arrow half picks a scope (this event, or this and all
      following), then "Leave event" after a divider. On desktop it is the second half of a split
      button, and `DComboButton` only takes a `DMenu` there. Split buttons elsewhere (eBay,
      Carbon, MUI, shadcn) open a menu from the arrow half, with the choices as radio items, never
      a combobox. No other `DComboButton` caller holds a value, so a select half would have one
      user. The rows don't say which scope is set; see "radio items in a menu" below.
    - ☑ poll: a ranked-choice option's rank (`poll-option-ranked-choice-dropdown.gjs`). A static
      `DSelect` that can't be emptied, named by its option's text, styled as the flat button it
      replaces. The trigger shows the number; the list marks both ends with the existing priority
      strings. Rows are list items without a tab stop of their own. Rows are now keyed by option id
      (#46941), so focus stays on the option just ranked.
    - ☑ live:
      - ☑ The voice and video settings modals (`modal/live-voice-settings.gjs`,
        `modal/live-video-settings.gjs`). Every field is a `DSelect`; the device fields use
        `SelectLiveDevice`, which keeps a held device that is no longer listed as "Unavailable"
        (`614d9479e42`).
      - ☑ The audio and video quick menus (`live/call-controls.gjs`). Their device and noise
        suppression rows are `@menuItem` selects instead of submenus (`614d9479e42`,
        `d1ffd8884e6`).
      - ☑ The layout row in the room's "More" menu (`live/room-page.gjs`). An `@menuItem` select
        whose icon shows the current layout (`d1ffd8884e6`).
    - ☑ discourse-workflows: the reference picker (`variable/reference-property-picker.gjs`). A
      single `DSelectList` in the menu the pill opens, opening on the current property, with the
      properties sorted by name. Any pick closes it through `@onSelect`, a re-pick included.
      "Edit code" stays below the list. Closing returns focus to the editor with the pill still
      selected, and the editor is named by its field's label.
    - ☑ discourse-workflows: the "Attributes" menu of a collection item
      (`configurators/fixed-collection.gjs`). A static multi `DSelect` with the caption
      "Attributes" and a count (`@maxVisibleChips={{0}}`), placed before the attribute inputs it
      controls. Attributes a field always shows for its type are locked. `@onSelect` shows an
      attribute's input, and `@onDeselect` hides it and resets its value.
  - Mixed, to decide (value rows beside commands): the bookmark menu's reminder times, boards'
    add-from-topic column menu, the rich editor's table menu (an alignment group among
    commands), the debug and admin dashboard checkbox panels, and the site
    traffic filter pills (they remove values but can't add any).
  - Trailing action options: three of these pickers end with a destructive action after a
    divider (the permission menu, revision visibility and "Going"). The action stays an option
    in the list, reached with the arrow keys and counted with the others, so a `:footer` button
    is ruled out. An option with `position: "end"` and `divider: "before"` sits there, so the
    other two can move the same way. "Going" stays on `DMenu` (see above).
- ☐ `registerTopicFooterDropdown` gains an opt-in key.
- ☐ Customer ports for the live patches on direct `DropdownSelectBox` invocations (caret icons
  and hidden titles).

### Wave 4: generic value selects and native selects

- ☐ `ComboBox` and `MultiSelect` with static content, period chooser, notifications filter.
  - ☑ Period chooser: a `DSelectPeriod` recipe (`ui-kit/select/recipes/periods`) on the Top list,
    the users directory and the gamification leaderboard (which can disable it). A static select
    named "Filter by period" that always holds a period and checks it. Each row is named by the
    period and described by its dates on a second line (the old rows read "MonthNov 1 – Dec 1" as
    one name). The trigger is a flat title with a calendar icon, one step above body size, and
    reads "Month · Nov 1 – Dec 1"; the dates are no longer uppercase. `@legacyKind` keeps the `.period-chooser` root class; the
    `-header` and `-row` classes, and the `.date-section` and `.top-date-string` spans, are gone.
    Outside repositories (`rg -uu`, checked 2026-12-01): 60 files in 50 repositories style those
    classes, and two themes import `PeriodChooser` directly (the official user card directory and
    one customer theme), which keep the old control until they switch.
    Later on the search logs list and term pages, and on the admin dashboard period selector
    (`DashboardPeriodSelector`, used by the Live plugin's Reports tab and one customer plugin).
    A divider sets "All time" apart from the periods with dates. `@periods` limits the list.
    `@onCustomRange` adds a "Custom…" row after a divider; choosing it opens the recipe's own dates
    dialog (a FormKit form with labelled From and To dates side by side, which refuses an end before
    the start), which hands back the range, so the gear button that opened the admin dialog is gone
    with the flag on. A held custom range (`@startDate`, `@endDate`) is checked, drops the ellipsis
    and shows its dates on the row and the trigger. The dialog's title and button are `@texts` keys
    (`customRangeTitle`, `customRangeApply`), because the admin strings are only loaded for staff.
  - ☑ Notifications filter (`templates/user/notifications-index.gjs`): a plain static `DSelect` at
    its only call site, with no recipe. It holds All, Read or Unread and can't be emptied. Its
    boxed trigger shows the `caption` text "Filter by" before the value, and that caption names
    the field, so screen readers hear it once. The caption is now sentence case ("Filter By"
    before), in `--token-color-text-subtle`. The old menu of `menuitemradio` rows is a listbox that checks the held value. The `.notifications-filter`
    root and its `-header`, `.filter-text` and `.header-text` classes are gone; the wrapper
    `.user-notifications-filter` stays. Outside repositories (`rg -uu`, checked 2026-12-01):
    three style the old control's classes (two themes and one customer plugin), three style
    only the wrapper, and one targets a class core no longer renders. None imports
    `NotificationsFilter`.
  - ◐ Preferences pages (`templates/preferences/` and the connectors plugins render into them),
    converted page by page. Each select is named by the caption already on the page through
    `@ariaLabelledBy`; captions without an id get one, and the digest and mailing list frequencies
    are named by their section titles. Fields keep their `@id` and classes.
    - Short fixed lists are static `DSelect`s that can't be emptied: emails 5 (plus the chat and
      policy frequencies), notifications 1 (plus live notifications, the assign reminder and chat's
      header indicator), profile 1, tracking 3 (plus assign's level when assigned) and interface 7
      (the theme, text size, homepage, title count, send shortcut, bookmark after notification and
      color mode). Chat's sound is static with a "None" row. The digest frequency loses its search
      box; it has 6 rows.
    - Lists that grow with the site or the user are typeaheads: the title, the flair and the
      primary group, which uses `DSelectGroup` (account), the region on the events plugin's
      `SelectRegion` (profile; the plugin's admin holidays page uses it too, without the "None"
      row) and both language pickers on `DSelectLocale` (interface). The title, flair, primary
      group and interface language take half the field, and the whole field below the `md`
      breakpoint (`common/base/user.scss`). The understood languages fill it, for their chips.
    - `DSelectLocale` lists each locale by its name in the interface language, with its own name
      below it, marked with `lang`. The interface language's "(default)" row stands for a user
      locale that is empty.
    - A single static or button trigger is as wide as its value, as select-kit's was
      (`d-select.scss`, at `:where` weight so a call site's width still wins). Compared flag off
      and on, same theme: the static selects differ only by the engine's side padding (2-3px).
    - Left on select-kit: the email and session wrench menus (`EmailDropdown`, `AuthTokenDropdown`),
      pending the choice between `DSelect` and `DMenu` for the `DropdownSelectBox` subclasses.
    - Outside repositories (`rg -uu`, checked 2026-12-02): none style these selects or drive them in
      tests.
  - ◐ Locale pickers on `DSelectLocale`, each behind the flag: the content language modal's
    understood languages, the category type's site text locale, the admin site texts and theme
    translations locales, the welcome banner form, the AI plugin's supported languages, the
    composer's translation language button (which gained `@icon` on the recipe), the wizard's site
    language and the `default_locale` setting field (`SettingFieldEnum` draws its
    `SelectControl`, which `locale_enum` swaps). Compared flag off and on: the site texts and
    welcome banner pickers look the same; the others were checked through their tests only.
    - Not converted: the locale list settings (`allowed_user_locales`,
      `content_localization_supported_locales`) stay on the generic list picker, because
      `allowed_user_locales` offers an "all" choice that isn't a locale. Native selects that list
      locales (the about page, the modal's interface language, post, tag and category
      localizations, the sidebar section form) wait for the FormKit `select` decision below.
    - Outside repositories (`rg -uu`, checked 2026-12-02): two theme files use
      `.translation-selector-container`, the theme page's wrapper, which stays.
- ◐ **FormKit `select` and `DNativeSelect`:** migrate every native select to `DSelect` or a recipe,
  and deprecate the markup forms. No in-place switch: FormKit's select takes its options as yielded
  markup (`<select.Option @value>label</select.Option>`), and a `DSelect` needs them as data, so a
  switch would have to read labels out of rendered blocks.
  - Decided (2026-12-02): `@type="select"` stays, and only its yielded markup is deprecated.
    Rejected: deprecating the whole control for a new data-only type (it gives up the obvious
    name, and every call site, helper and registry would change type), and one control type per
    recipe (each repeats the contract wiring, and FormKit would follow the recipe catalogue).
  - ✅ The control (`fk/control/select.gjs`) has three modes, chosen in this order: a yielded block
    (markup, native in both flag states), `@recipe` (a curried recipe), or data (DSelect's data
    arguments passed through, `@multiple` included). It passes the field's contract itself (`@id`,
    `@ariaLabelledBy` from the field's label id, `@describedBy`, `@invalid`, `@ariaRequired`,
    `@disabled`, the value and the none rule), so a call site can't leave a select unnamed. A
    hidden title still names the select. Clicking the title focuses a static select.
  - `@multiple` belongs to the field, never to a recipe. A field stores the options' own values
    with the flag off and on.
  - The flag only keeps migrated fields as they are. With it off, a field using nothing beyond a
    plain list, the field names, `@multiple` and the `disabled` setting renders the old control
    (FormKit's own native select, or select-kit's `MultiSelect` for `@multiple`). A field using
    anything else renders `DSelect`, or its recipe, whatever the flag says.
  - Yielded options fire `discourse.legacy-select.form-kit-option-yield` (since 2026.12), which notifies
    admins in production. Markup keeps working until the release that removes it.
  - ✅ The FormKit test helpers drive a select field whatever renders it (2026-12-03).
  - ✅ Every recipe a field can hold forwards the field's arguments (`FORM_FIELD_ARGS`), checked
    per recipe and argument by `recipe-args-test.gjs` (2026-12-03). `DSelectPeriod` and
    `DSelectPermission` can't hold none, so they take no `@noneOption` or `@clearMode`.
  - ✅ The shared renderers pass their options as data (2026-12-03): the enum setting field's
    flag-off branch (a stored value that is no longer a choice still shows after a disabled none
    row), the workflows schema select (typeahead for every schema list, storing each option's own
    value), and the data explorer's nullable boolean (static).
  - ✅ Core and the bundled plugins pass every FormKit select's options as data (2026-12-03): 77
    controls in 46 files, `static` for fixed lists under 10 and `typeahead` for site data and
    longer lists. With the flag off a pick now stores the option's own value, so the 14 fields
    with numeric or boolean values store a number or boolean where they used to store a string;
    no consumer compared them to a string, and the category's sort direction and search priority
    lost their string converters. FormKit's `2em` select height applies to the native select
    only, and a DSelect in a select field fills the field's width. The system page objects drive
    a select field whatever renders it.
  - ✅ The recipe fields and focus (2026-12-03). The understood languages are a select field
    with `@multiple` and `DSelectLocale`, and their flag-off list is the locales they listed
    before. The flags form's `appliesTo` is a static multiple select field. The welcome banner's
    locale keeps select-kit's filterable combo box with the flag off, so its flag switch wraps
    the whole field: off, the old custom field; on, a select field with `DSelectLocale` and an
    `@onSet` that reloads the texts. The category and tag choosers are named by the field's
    label while the title shows. The error summary and the workflows form skip DSelect's hidden
    input when they pick what to focus. A select field's multi-select fills the field on admin
    pages too.
  - ✅ The deprecation is on (2026-12-03). Core and the bundled plugins yield no options, and
    QUnit raises on the deprecation, so a test that renders markup fails unless it silences it on
    purpose. Outside core (`rg -uu` over every cloned repository, checked 2026-12-03), only
    custom plugins still yield options: 12 controls in 6 plugins, two of them through the legacy
    field yield. No official or third-party plugin or theme does.
  - ✅ Docs (2026-12-03): the FormKit guide's Select section and its select helpers, the
    `DSelect` README's FormKit section, the migration guide notes and ROLLOUT's wave 4.
  - Removing the markup branch waits for the end of the deprecation period.
  - Done (2026-12-03): `DNativeSelect` renders fire `discourse.legacy-select.native-select` while
    the flag is on, once per caller; admins are notified in production. Core renders none with
    the flag on. The two shim paths get no notice of their own: a render through them fires the
    same one, and the existing `discourse/ui-kit-imports` lint rule rewrites them. A lint rule
    against `discourse/ui-kit/d-native-select` itself waits until core stops importing it.
  - In progress (2026-12-03): the `DNativeSelect` invocations move to `DSelect` behind the flag
    before the deprecation. Done: the topic timer type (static, named "Timer type", no none row),
    the AI report period, the bundle analyzer scope (always `DSelect`, a development tool), the
    blog's five, the sidebar section form's two (on `DSelectLocale`, which now takes `@locales`
    wrapped with `selectOption`) and the two `DFilterControls` dropdowns. Those are static by
    default; a consumer passes `@dropdownVariant="typeahead"`, or one per key, for a list built
    from the site's data (report groups, emoji groups, AI agent features, AI log models, blogs).
    The variant never follows the option count, so a select keeps its role and keys as data grows.
  - Deferred (2026-12-03): a static `DSelect` sizes to its current label, where a native select
    keeps its longest option's width, so a filter row shifts when a longer option is picked. The
    filter dropdowns get a minimum width for now. Whether the engine should size the trigger, or
    the list, to its options is open.
  - Inventory (`rg -uu`, checked 2026-12-02; each production item read and classified):
    - Core and bundled plugins, FormKit: 80 select controls with 104 options in 49 files. 73
      fields set `@type="select"`, one styleguide wrapper passes it on, three AI fields compute it
      (enum options), the query parameter form's nullable boolean computes it, and two controls get
      their field from a parent: the enum setting field (its native branch, while the flag is off)
      and the workflows `select` renderer, which every workflow property of that type uses. 70 loop
      over a list, 10 list fixed options.
    - Core and bundled plugins, `DNativeSelect`: 12 invocations with 21 options in 8 files: the
      topic timer form, the sidebar section form (2), `DFilterControls` (2, already data-driven,
      so it converts inside the primitive), the bundle analyzer dev tool, the blog plugin (5 in 3
      files) and the AI reports dashboard.
    - Module paths: `discourse/ui-kit/d-native-select`, and the shims `discourse/components/d-select`
      and `discourse/ui-kit/d-select` (`ui-kit-shims.js`), which also load it.
    - Outside repositories: 9 files, all plugins, no themes. FormKit `@type="select"` 10 fields in
      5 files, the deprecated `field.Select` yield 2, `DNativeSelect` 4 in 3 files, and the
      `discourse/ui-kit/d-select` shim 2 in 2 files. One system spec drives a legacy `field.Select`.
      No outside stylesheet targets these classes.
    - Value types: the native select reports every value as a string (`event.target.value`); a
      `DSelect` reports it as given. 34 core option values are id expressions (`group.id`,
      `theme.id`, …), so a migrated field may start storing numbers. Check each at migration.
    - Test infrastructure on the native element: `form-kit-helper.js` (which already handles a
      `DSelect` control), `form-kit-assertions.js`, `d-native-select-assertions.js` and the system
      spec page object `form_kit.rb`. 12 JS test files drive the native element directly.
    - Not settled: 20 JS test files and 24 system specs (57 calls) pick values through the helpers,
      and which of those fields are selects isn't readable statically; 66 test files match a broad
      `select` element selector, mostly the engine's own tests. Running the suites with the switch
      on settles these.
    - Styles: 16 rules in 11 core files target `.form-kit__control-select`,
      `.form-kit__field-select` or `.d-native-select`.

## To investigate

- ☐ **A held value that hasn't loaded may hand Enter to row one (unverified).** A single
  `typeahead` or desktop `static` DSelect enters with `selected-or-first`
  (`variant-presenter.ts`, `entryFocus`). With a `@load` source that pages, the held value may be
  on a page that hasn't loaded. The cursor would then fall back to the first row, and Enter on
  opening would replace the held value with it. Not reproduced yet. Try a paged `@load` whose held
  value sits past the first page (given through `@valueRecords`), open it, and check which row is
  active and what Enter emits. If confirmed, entering with `selected-or-none` whenever a value is
  held should fix it, which is what DSelectList already does. Pin it with a failing test first.

- ☐ **Size the panel from its rows instead of a hand-picked floor.** A panel is as wide as its
  trigger (`@matchTriggerWidth`), lifted to `--d-select-menu-min-width` (12em by default). That
  floor doesn't know the rows, so a narrow trigger wraps long labels, and a selected row wraps
  sooner because its label turns bold. Seven callers set their own floor (14em, 16em or 20em), and
  the workflows attributes menu is the eighth. CSS alone can't size from the rows: a virtualized
  list positions its rows absolutely, so `max-content` doesn't see them. Look for a way to measure
  the widest label once per option set, in its selected weight, and size the panel from it,
  capped by the viewport.

- ☐ **Webhook events as a list (not a migration).** The webhook form picks individual events
  from a grid of checkbox groups (`WebhookEventChooser` in `webhooks-form.gjs`), one column pair
  per event group. Long labels wrap word by word in the narrow columns. Check whether a
  `DSelectList` with `@multiple` and `@groupBy` on the event group can replace it.

- ☐ **Radio items in a menu (decide later; outside the select work).** `DDropdownMenu` is a
  plain list of buttons inside a `DMenu` whose content is a `dialog`. A menu that marks a current
  choice can only show it with a class and an icon, so screen readers don't hear it: "Going", the
  editor's Text sizes and Lists, and the navigation dropdowns. Chat's channel list filter and sort
  already do it by hand (`menuitemradio` with `aria-checked`). React Aria lets each section of a
  `Menu` hold its own selection beside plain action items, and shadcn uses
  `DropdownMenuRadioGroup`. Giving `DDropdownMenu` menu semantics (`menu`, `menuitem`,
  `menuitemradio` with `aria-checked`, `separator`, arrow keys) would fix them all. It is a
  ui-kit change that needs its own plan.

## Exit criteria

- Every family above has joined, on the primitive the guideline picks.
- FormKit and native consumers pass in both modes, including mobile.
