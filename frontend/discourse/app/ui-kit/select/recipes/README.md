# Select recipes

Notes for writing and changing the recipes in this folder. A recipe is a `DSelect` specialized for one kind of value, such as categories or tags. The engine is described in [the select README](../README.md) and the [selects guide](../../../../../../docs/developer-guides/docs/03-code-internals/34-select.md).

## What a recipe does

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

Each recipe's root carries its own block class, named after the recipe: `d-select-category`,
`d-select-tag`, `d-select-tag-filter`, `d-select-user` and so on. Style a recipe through that
block, and a single place through a class the call site adds. The old select-kit names
(`.category-chooser`, `.mini-tag-chooser`, `.tag-drop`) are never on the new controls.

Until cleanup, `@legacyKind` carries the replaced select-kit name(s) for the `modifySelectKit`
deprecation only; it is never rendered and does not match `forKind`.

## In a FormKit form

A FormKit field renders `DSelect` through `@type="select"`, with `@options` or a curried recipe in
`@recipe`. The field passes the id, the label and description ids, the required, invalid and
disabled states, `@multiple`, the none option and `@onChange`, so a call site doesn't wire them.
The FormKit guide's Select section
(`docs/developer-guides/docs/03-code-internals/22-form-kit.md`) lists the arguments; a recipe
used there forwards `FORM_FIELD_ARGS` (see [What a recipe does](#what-a-recipe-does)).

## What the engine already does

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
  `-internals/engine/types.ts`).

Presentation:

- `@caretIcon={{hash open closed}}` sets the caret, and extensions override it as the core
  `caretIcon` config key (`-internals/coordinators/d-select/presenter.ts`,
  `-internals/engine/extensions.ts`). A recipe never tracks open state to draw its own.
- `@texts` (`ariaLabel`, `placeholder`), `@ariaLabelledBy`, `@id` and `@describedBy` name and
  describe the control. A recipe sets its own defaults through `@kindTexts` and forwards `@texts`
  untouched (see [Texts](../../../../../../docs/developer-guides/docs/03-code-internals/34-select.md#texts)).
- `@kindConfig` declares only rules the engine has no argument for.

Shared helpers outside the engine: `makeArray` (`lib/helpers.ts`) normalizes one-or-many values,
`removeAccents` (`lib/utilities.ts`) folds accents, and the `ui-kit/helpers/` badges
(`dCategoryBadge`, `dDiscourseTag`) render domain records. A domain model's statics, such as
`Category.findByIds`, `findByIdsOrLoad`, `asyncFindByIds`, `search`, `searchCategories`,
`matchesSearch` and `asyncFindDescendants`, answer lookups and searches; a recipe calls them instead of wrapping them in a `lib/*-source`
module.

## Tag recipes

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

## Category recipes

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

## User and group recipes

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

## Topic recipes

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

## Permission recipe

**`DSelectPermission`** (kind `select-permission`) picks one permission from a short list, as a
static select. `@options` takes the permissions as records `{ id, name, description? }` or as
options; each is described by its record's `description` unless the caller's settings give
another. `@value` and `@onChange` use the permission's id. With `@onRemove`, a Remove action
option follows the permissions after a divider; picking it closes the list and calls
`@onRemove` instead of changing the value. A permission picker is named "Permission" unless the
call site names it; the access control names each row's picker after its grantee.

## Locale recipe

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

## Badge recipe

**`DSelectBadge`** (kind `select-badge`) picks one badge from a list the caller already holds.
`@options` takes badge records (or options of them), `@value` and `@onChange` use the badge's id,
and `@noneOption` emits `null`. Each badge shows its uploaded image, or else its icon, before its
name, in the list and in the trigger; class-style icon names such as `fa-certificate` are
converted. The recipe draws both in its own `:option` and `:selection` blocks, because the select
has no notion of an image, inside the shared `d-select__glyph` (see
[Custom option content](../../../../../../docs/developer-guides/docs/03-code-internals/34-select.md#custom-option-content)). Like any `:selection` block, the glyph is hidden while a typeahead
trigger is focused. Unlike other recipes, it takes no `:option` or `:selection` block from the
call site: drawing every badge the same way is what the recipe is for.

`@descriptions` adds each badge's description under its name in the list, for pickers where the
name alone doesn't say what is being granted. Descriptions may hold markup, so the recipe reads
them as plain text without loading or running anything in them, and cuts one longer than 200
characters short (the server allows 500).

## Form template recipe

**`DSelectFormTemplate`** (kind `select-form-template`) picks form templates by name. The server
can't search them, so the recipe fetches every template the user can see once, sorts them by
name and hands them to the select as `@options`, which searches them in the list.
`@formTemplateIds` limits the list to those templates, and a new set of ids changes the list
without fetching again. `@value` and `@onChange` use the template's id, or an array of ids with
`@multiple`. The picker is named "Form template", or "Form templates" when it holds several, and
says "No form templates yet" when there are none at all.

## Color palette recipe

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

## Time zone recipe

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

## Font recipe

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

## Recipe config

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

## Recipe texts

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
