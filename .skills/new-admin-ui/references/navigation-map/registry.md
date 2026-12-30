# One navigation map

Start with the feature ID in `config/admin_features.yml` or the owning plugin's `config/admin_features.yml`. Follow the same `item/tab` key through placement, rendering and tests. A section is where an item is listed. Moving it on the spike should leave its ID, URL and settings intact.

## Place an entry on the spike

1. Check for an existing feature or tab. Use a shortcut to offer another way in. Avoid duplicating the feature, a setting or the sidebar map. IDs must be stable. Feature IDs are unique across plugins and core, distinct from group and section destinations, and tab IDs are unique within a feature.
2. `sections` hold items. A section's `order` puts listed features first when present. `groups[].entries` combine sections into pages of cards, with optional headings. `sidebar[].links` reference those groups under headings that don't collapse. In the sidebar a group's name links to its page of cards, and its arrow opens one link per card, in card order, built from this map. `hidden` omits cards from section listings without revoking access. For example, follow `community` through its group to the `spaces` section.
3. Add the feature under `features` with `section`, `item` and sibling `tabs`. For another tab on an existing feature use a plugin's top-level `tabs`, naming `section`, `item`, optional `after` or `before`, and nested `tab`. Anchors use IDs. The server resolves chains and appends unplaced entries when anchors are missing. A plugin can declare sections on the spike. Verify that their group actually exposes them.
4. Choose the first useful tab deliberately. A list such as API keys leads when present. Advanced is always last and admin-only. A YAML `overview: true` needs a [server summary](../backend/registry-and-rollout.md). Use `tiles` for grouped tab cards and `heading` for grouping feature cards. Use `moderator` only with matching server access. `requires_setting` needs a client-readable setting and `requires_user` a current-user capability.
5. Add sentence-case strings under `en.admin_js.admin.new_navigation.registry` in the owner's `config/locales/client.en.yml`. Use `sections.<id>`, `items.<id>`, `tabs.<item>.<tab>` with `name` and optional `description`. IDs use hyphens in YAML, underscores in translation keys. Preserve search vocabulary via `keywords` arrays of translation keys with pipe-separated terms. Check icon availability.
6. Connect [settings](../settings/placement.md), [page rendering](../user-interface/pages.md) and [old links](../routing/urls.md). Check the card, sidebar highlight, breadcrumb, command center result and direct URL all agree.

## Page names and icons on the spike

Check which route owns the page before adding metadata. History and favorites share `pageLocation` in `admin/lib/admin-ia-page.js`.

- For a route owned by a tab, reuse the tab's key and its feature's icon. Dashboard and All settings already have tabs even though they have their own routes. A generated Advanced tab falls back to the feature key. A section such as Appearance has its own key and icon.
- For a standalone route, use core's top-level `pages` in `config/admin_features.yml`. Declare `route`, `name_key` (the full client translation key) and `icon`. Add `moderator: true` only when the route allows it. Home, History and Recent changes are examples. History can be starred and skips recording itself.
- Keep keys stable. `app/lib/admin-ia-i18n.js` derives `nameKey` for sections, items and tabs. `adminIaPages()` exposes standalone declarations. `AdminFeatures.icon_for_page` indexes the merged registry, including tabs plugins add to other features. Avoid parallel route or icon lists in Ruby and JavaScript.

For [saved visits](../database/history-and-favorites.md), check both the key returned by `historyPageForRoute` and its current label in `historyPageTitles`. Use `tests/unit/lib/admin-ia-page-test.js` and `spec/lib/admin_features_spec.rb` to verify both sides.

## Plugin ownership

`Plugin::Instance#admin_features` in `lib/plugin/instance.rb` documents the schema. Keep feature-specific code, redirects and translations with the plugin. The loader also reads disabled plugins so users can find their switches. Guard plugin routes that disappear when disabled. Keep the settings path usable and remove dead shortcuts. Preserve the Plugins list as a fallback for unplaced third-party plugins.

This excerpt from `spec/fixtures/admin_feature_plugin/discourse-foo/` shows a single settings tab and its old URL.

```yaml
settings_tab: foo/settings
features:
  - section: writing
    item:
      id: foo
      icon: bolt
      toggle_setting: foo_enabled
    tabs:
      - id: settings
        groups:
          - id: credentials
            settings: [foo_api_key]
redirects:
  - from: /admin/plugins/discourse-foo/settings
    to: /admin/features/foo/settings
```

For bundled declarations, follow `plugins/discourse-solved/config/admin_features.yml` for explicit `item.plugin`, grouped settings and a switch. See `plugins/blog/config/admin_features.yml` for a tab on someone else's feature, and `plugins/discourse-workflows/config/admin_features.yml` for a tool. The server tags plugin ownership. Check the bundled placement spec, which also inspects the raw YAML.

## Trace missing or duplicated entries

- `lib/admin_features.rb` safely loads YAML. `lib/admin_feature_data.rb` merges plugin data, computes `hasSettings`, and filters the result. Registry fields become camelCase in JS. Redirect keys retain their spelling. Inspect the [payload](../backend/registry-and-rollout.md) before changing the UI.
- On the spike, `app/lib/admin-ia-sections.js` builds section and route data. `admin/lib/admin-ia-registry.js` resolves localized entries, available tabs, setup, Advanced, duplicate destinations, shortcuts and moderator visibility. `everyTab: true` includes unavailable tabs for placement. Use visible entries for links.
- Trace `app/lib/sidebar/admin-new-navigation.js`, `admin/lib/admin-ia-breadcrumbs.js`, `admin/lib/admin-ia-actions.js` and `app/static/command-center/providers/admin-provider.js` for consumers. Moderators reach shared features through Moderation. Do not maintain a second moderator registry.
- The sidebar can't import the admin bundle, so `groupSection` in `admin-new-navigation.js` works out a group's cards itself. The unit test "a group links to its page, and to each of its cards" compares it with `findAdminIaPage`. `app/lib/admin-ia-routes.js` and `tabAvailable` in `admin-ia-sections.js` hold the availability rules both use. The `admin-sidebar-groups` service keeps at most one group open. Going to a feature opens its group and closes the one you left. A favorite feature only closes. A group's name links to its page and, like Home and a feature's tabs, opens and closes nothing. The arrow opens and closes a group without leaving the page. A group's name is highlighted for the pages in it while the group is closed, and for a page without a link (Updates › Experimental) while it is open. Nothing is stored. A page in Favorites is highlighted there, not in its group. A favorite tab shows only the tab's name, unless another favorite would read the same.
- On #48153 the core map currently lacks the spike's `sidebar` declaration, the admin helpers live under `admin/lib/`, and the registry promotes Overview to first position. Reconcile the rule and its coherence test when extracting list-first behavior. The spike relies on declaration order for that decision.

## Refresh and verify

`tests/fixtures/admin-ia.json` is generated. Changes to standalone pages, core tabs, redirects or setting placement can affect it. Read `spec/lib/admin_features_spec.rb` on the target branch. **The plugin mode differs.** Run the matching command only when the fixture should change, then review its diff.

```sh
# Spike, core only
LOAD_PLUGINS=0 UPDATE_ADMIN_IA_FIXTURE=1 bin/rspec spec/lib/admin_features_spec.rb
# Rollout, only when explicitly working on #48153
LOAD_PLUGINS=1 UPDATE_ADMIN_IA_FIXTURE=1 bin/rspec spec/lib/admin_features_spec.rb
```

Use `spec/lib/admin_feature_data_spec.rb`, `spec/lib/admin_feature_data_example_plugin_spec.rb` and `spec/integrity/admin_features_spec.rb` for placement. In QUnit use `tests/helpers/admin-ia-helpers.js` for plugin declarations, tab settings and requests. Check `tests/unit/lib/admin-ia-registry-test.js`, `admin-ia-coherence-test.js`, `tests/acceptance/admin-features-sections-test.js` and `admin-features-moderators-test.js`. For cross-plugin changes, `LOAD_PLUGINS=1 bin/rspec spec/system/admin_everything_on_plugin_pages_spec.rb` exercises the live map and coherence rules with plugins enabled.
