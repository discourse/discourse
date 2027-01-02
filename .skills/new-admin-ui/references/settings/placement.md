# Give each visible setting one home

First find the [feature and tab](../navigation-map/registry.md) that own the task. Keep the setting's existing key, value, type, validation, dependencies, client exposure and classic `area` unless changing them is part of the task. Placement is definition metadata. It requires no change to stored values.

## Declare ownership

- Core uses `config/site_settings.yml`. Add `admin_tab: item-id/tab-id` to the definition. For example, `navigation_menu` keeps `area: "navigation"` and has `admin_tab: navigation/navigation` with `admin_level: common`. Convert a scalar to a mapping with exactly the same `default` when needed.
- A plugin normally sets a default tab in its own map. For example, `plugins/discourse-solved/config/admin_features.yml` sets `settings_tab: solved/settings`. Visible settings in `plugins/discourse-solved/config/settings.yml` inherit that tab at **common**. Override `admin_tab` or `admin_level` for exceptions. Hidden settings do not inherit the default. Keep their visibility intentional.
- `lib/site_setting_extension.rb` validates two slash-separated lowercase alphanumeric or hyphenated IDs and the level. Specifying a level without a resolved tab fails. Without a level, a placed **core** setting defaults to **advanced**. `default_locale` is placed in Ruby. `SiteSetting.admin_placements` feeds `admin_tab_settings` in definition order.
- Choose a real subject tab even for advanced or legacy settings. Do not target the synthesized Advanced tab. Keep inline dependents with a parent at the same tab and level. Preserve hidden or conditional dependency behavior when changing cards.

| Level | Result |
| --- | --- |
| `common` | Normal tab field. The feature switch is edited in the header and left out of the body. |
| `form` | Edited through the tab's form or custom page. Simple forms can include these names. Check the editor actually renders the field once. |
| `advanced` | Collected across the feature into a trailing dense Advanced list, created when needed. |
| `legacy` | Retains its association. Editable through All settings only, with a count where applicable. |

`tabSettings` in `admin/lib/admin-ia-registry.js` resolves levels. An explicit tab `settings` list or hash takes precedence over `adminTabSettings`. Prefer placement at the setting definition. A tab's `groups` lay out already assigned names in ordered cards. Put headings under `en.admin_js.admin.new_navigation.settings_form.groups.<id>`. Ungrouped names follow in an untitled card. Custom group components may load additional fields, including explicitly permitted hidden About fields.

## Follow an edit

1. `admin/components/admin-feature-tab.gjs` supplies names and groups to `AdminSettingsForm`. The form uses `admin/services/admin-site-setting-store.js` with `filter_names` on `/admin/config/site_settings.json`. It maps wire values to fields, buffers edits and re-synchronizes drafts without resetting focus. Preserve loading and race handling when changing tabs.
2. `admin/services/site-setting-change-tracker.js` coordinates a single Save bar, confirmations, backfills, discard and unsaved navigation. It calls `SiteSetting.bulkUpdate`. Keep server validation in `Admin::SiteSettingsController` and `SiteSetting::Update`. The About editor allows specific hidden keys and derives cooked content on the server. #48153 gates that exception per viewer. Never broadly allow hidden keys.
3. Check All settings via `admin/lib/admin-ia-all-settings.js`. It mirrors the sidebar's sections, the features on their pages of cards and the features' tabs, in the same order (see the [invariants](../../SKILL.md#invariants)). A hidden feature such as Updates comes last in its section. It preserves unavailable homes without dead links, and lists unplaced settings before Legacy. “No other home” is a fallback. Avoid creating new exceptions for bundled settings.
4. Recent changes uses `admin/lib/admin-setting-changes.js` and the staff action log's `change_site_setting` entries. It is separate from browsing History. Check `canRevert`, editable names, redacted secrets, older unserializable uploads and empty values. Revert goes through the setting update endpoint.

## Feature switches

The header's On/Off switch edits the feature's enabling setting across all tabs. For example, the Backups item in `config/admin_features.yml` declares `toggle_setting: enable_backups`. Restore has its own setting, `allow_restore`, so On and “Restore is currently disabled” can appear together.

1. `AdminFeatureItemHeader` calls `toggleSettingFor(item.id)` in `app/lib/admin-ia-sections.js`. `AdminFeatureToggle` renders a `DToggleSwitch` for admins when the setting is available. A locked setting disables the control. `AdminFeatureTab` omits the header setting from its form to avoid a duplicate editor.
2. `admin/services/admin-feature-toggles.js` batches the boolean names from `allToggleSettings()` in a cached GET to `/admin/config/site_settings.json` with `filter_names`. The service tracks values across pages. The YAML names the setting, while the server supplies its current value.
3. Enabling saves immediately. Disabling asks for confirmation and names affected dependents. The service updates the switch optimistically and calls `SiteSetting.update` in `admin/models/site-setting.ts`, bypassing the form Save bar. For Backups this sends PUT `/admin/site_settings/enable_backups` through the normal settings controller. A failed write restores the previous state and shows the error.
4. On success the service updates client-exposed `siteSettings`, calls `adminSiteSettingStore.switched`, marks the session for refresh, emits `site-settings:saved` and rechecks setup requirements. In the other direction, editors such as All settings and Recent changes call `adminFeatureToggles.saved` after saving so the header follows them.

For a feature controlled by its own upcoming change, declare `upcoming_change` on the item instead. See `plugins/discourse-workflows/config/admin_features.yml`. In `admin/lib/upcoming-change-switch.js`, On means the audience is other than `no_one`. The service uses PUT `/admin/config/upcoming-changes/toggle` to respect audience constraints. This is separate from the [admin rollout gate](../backend/registry-and-rollout.md).

When validation can prevent enabling a switch, declare `setup_settings` or `setup_feature`. Use [the setup endpoint](../backend/registry-and-rollout.md) to explain what is missing. A disabled plugin with only hidden settings needs a useful destination for old settings links. A plugin page that edits its own settings can use `settings_page: true`.

## Check placement and values

```sh
bin/rspec spec/integrity/admin_features_spec.rb spec/integrity/site_setting_spec.rb spec/lib/site_setting_extension_spec.rb
bin/qunit frontend/discourse/tests/integration/components/admin-features/admin-settings-form-test.gjs
bin/qunit frontend/discourse/tests/integration/components/admin-features/admin-feature-toggle-test.gjs
```

Check the affected component, All settings, switch, save/discard, invalid input, dependency changes and classic behavior on rollout. Refresh the [fixture](../navigation-map/registry.md) if the resolved map changed.

For large moves compare parsed core and bundled definitions to each branch's merge base, normalizing scalar defaults and omitting only `admin_tab` and `admin_level`. At the inspected revisions all 1,977 existing definitions retained their defaults. #48153 only added `admin_new_navigation` after normalization. The spike added hidden `admin_spike_hosted` and expanded `about_page_hidden_groups.area` to `group_permissions|about`. Recheck the live diff before assuming a change is placement-only.
