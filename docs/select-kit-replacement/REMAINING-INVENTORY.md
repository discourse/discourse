# Remaining select-kit renders (verified 2026-12-03)

Every place in core, its admin, the bundled plugins and the bundled themes where select-kit
still renders while `enable_new_select_controls` is on. Checked on `select-kit-rework` at
`52b8524c0d2`. Tests and generated type declarations are out of scope.

## Totals

- **Still select-kit with the flag on:** 169 render sites, 18 of them styleguide demos.
- **Already switched:** 256 render sites sit in a flag-off branch, so they render select-kit
  only with the flag off.
- **Subclass components outside `select-kit/`:** 28. Three render only from flag-off branches
  (`region-input`, the templates plugin's `tag-drop`, the access-control grantee chooser), and
  three are internal parts of another picker. The other 22 are live.
- **Not rendered by core:** `DTimeInput` (deprecated, kept for third parties).
- **Unresolved:** none.

## Method

- **Scope:** all 5,673 production `.gjs`, `.gts`, `.js` and `.ts` files under
  `frontend/discourse/{app,admin,select-kit}`, `plugins/*/{assets,admin/assets}` and `themes/`.
  Outside that, the only files importing select-kit are core tests (24) and generated type
  declarations (96). There are no `.hbs` files and no components looked up by string.
- **Templates:** parsed with `content-tag` and `@glimmer/syntax`. Each render records every
  enclosing `if` and `unless`; an `{{else if}}` is a nested block.
- **Imports:** every import resolved to a file, including plugin and relative paths. One
  dynamic `import()` loads a select-kit component (`tags/index.gjs:15`) and is included.
- **What counts as select-kit:** everything under `select-kit/components`, and files whose
  default export extends one, through the whole subclass chain. Subclasses declared and
  rendered in the same file, or imported by name, were found separately and added.
- **Already switched:** the nearest flag condition puts the render in the flag-off branch. Two
  use a combined condition or a getter and were read by hand (`invite-panel.gjs:524-543`,
  `form-kit/components/fk/control/select.gjs:97`).
- **Live:** no enclosing flag, in a file reachable from what Ember loads by convention (route
  templates, routes, controllers, connectors, initializers, services). For files reached only
  through a JavaScript map, a getter or `modal.show`, none of the files making that choice
  mentions the flag. The wizard dropdown picks its picker in a getter, and the flag only
  switches its plain `ComboBox` (`static/wizard/components/fields/dropdown.gjs:89-109`).
- **Checked:** every cited line was re-read and holds the tag it names.

## 1. Action menus (DropdownSelectBox and its subclasses, wave 3, to DMenu): 22

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/admin/components/admin-new-bot-button.gjs:52` | `dropdown-select-box` | core admin |
| `frontend/discourse/admin/templates/admin-user/index.gjs:1038` | `dropdown-select-box` | core admin |
| `frontend/discourse/app/components/bookmark-list.gjs:221` | `bulk-select-bookmarks-dropdown` | core app |
| `frontend/discourse/app/components/bookmark-list.gjs:408` | `bookmark-actions-dropdown` | core app |
| `frontend/discourse/app/components/d-navigation.gjs:432` | `categories-admin-dropdown` | core app |
| `frontend/discourse/app/components/d-navigation.gjs:452` | `tag-category-admin-dropdown` | core app |
| `frontend/discourse/app/components/reviewable-bundled-action.gjs:64` | `dropdown-select-box` | core app |
| `frontend/discourse/app/components/topic-footer-buttons.gjs:184` | `dropdown-select-box` | core app |
| `frontend/discourse/app/components/user-preferences/user-passkeys.gjs:259` | `passkey-options-dropdown` | core app |
| `frontend/discourse/app/templates/group/index.gjs:50` | `bulk-group-member-dropdown` | core app |
| `frontend/discourse/app/templates/group/index.gjs:257` | `group-member-dropdown` | core app |
| `frontend/discourse/app/templates/preferences/account.gjs:117` | `email-dropdown` | core app |
| `frontend/discourse/app/templates/preferences/second-factor.gjs:64` | `token-based-auth-dropdown` | core app |
| `frontend/discourse/app/templates/preferences/second-factor.gjs:100` | `security-key-dropdown` | core app |
| `frontend/discourse/app/templates/preferences/second-factor.gjs:145` | `two-factor-backup-dropdown` | core app |
| `frontend/discourse/app/templates/preferences/security.gjs:112` | `auth-token-dropdown` | core app |
| `frontend/discourse/app/templates/tags/index.gjs:76` | `tags-admin-dropdown` | core app |
| `frontend/discourse/app/templates/user/collapsed-info.gjs:100` | `dropdown-select-box` | core app |
| `plugins/chat/assets/javascripts/discourse/components/chat-message-actions-desktop.gjs:224` | `dropdown-select-box` | plugin chat |
| `plugins/discourse-assign/assets/javascripts/discourse/components/assigned-topic-list-column.gjs:25` | `assign-actions-dropdown` | plugin discourse-assign |
| `plugins/discourse-assign/assets/javascripts/discourse/components/assigned-topic-list-column.gjs:32` | `assign-actions-dropdown` | plugin discourse-assign |
| `plugins/discourse-assign/assets/javascripts/discourse/components/assigned-topic-list-column.gjs:40` | `assign-actions-dropdown` | plugin discourse-assign |

## 2. Notification level (deferred to last, see ROLLOUT.md): 6

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/app/components/groups-form-interaction-fields.gjs:145` | `notifications-button` | core app |
| `frontend/discourse/app/components/nested/floating-actions.gjs:50` | `topic-notifications-button` | core app |
| `frontend/discourse/app/components/topic-footer-buttons.gjs:258` | `topic-notifications-button` | core app |
| `frontend/discourse/app/components/topic-footer-buttons.gjs:297` | `topic-notifications-button` | core app |
| `frontend/discourse/app/components/topic-timeline/container.gjs:723` | `topic-notifications-button` | core app |
| `frontend/discourse/app/templates/user.gjs:493` | `user-notifications-dropdown` | core app |

## 3. Domain pickers that already have a recipe (group, category, user, period): 10

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/admin/components/dashboard-period-selector.gjs:26` | `period-chooser` | core admin |
| `frontend/discourse/admin/templates/admin-search-logs/index.gjs:10` | `period-chooser` | core admin |
| `frontend/discourse/admin/templates/admin-search-logs/term.gjs:18` | `period-chooser` | core admin |
| `plugins/blog/admin/assets/javascripts/discourse/components/blog-settings.gjs:192` | `category-chooser` | plugin blog |
| `plugins/discourse-adplugin/admin/assets/javascripts/admin/components/dfp-category-setting-form.gjs:103` | `category-chooser` | plugin discourse-adplugin |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-external-agent-editor.gjs:309` | `group-chooser` | plugin discourse-ai |
| `plugins/discourse-assign/assets/javascripts/discourse/components/assignment.gjs:95` | `email-group-user-chooser` | plugin discourse-assign |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/group-select.gjs:108` | `group-chooser (local subclass at :11)` | plugin discourse-workflows |
| `themes/concord/javascripts/discourse/components/modal/channel-privacy.gjs:242` | `group-chooser` | theme concord |
| `themes/concord/javascripts/discourse/components/modal/create-channel.gjs:229` | `group-chooser` | theme concord |

## 4. Generic value selects (ComboBox, MultiSelect, wave 4): 99

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/admin/components/admin-penalty-post-action.gjs:77` | `combo-box` | core admin |
| `frontend/discourse/admin/components/admin-penalty-reason.gjs:60` | `combo-box` | core admin |
| `frontend/discourse/admin/components/admin-penalty-reason.gjs:79` | `combo-box` | core admin |
| `frontend/discourse/admin/components/emoji-uploader.gjs:109` | `combo-box` | core admin |
| `frontend/discourse/admin/components/modal/install-theme.gjs:33` | `combo-box` | core admin |
| `frontend/discourse/admin/components/report-filters/group.gjs:23` | `combo-box` | core admin |
| `frontend/discourse/admin/components/report-filters/list.gjs:8` | `combo-box` | core admin |
| `frontend/discourse/admin/components/schema-setting/types/enum.gjs:15` | `combo-box` | core admin |
| `frontend/discourse/admin/components/screened-ip-address-form.gjs:116` | `combo-box` | core admin |
| `frontend/discourse/admin/components/upsert-category/moderation.gjs:229` | `combo-box` | core admin |
| `frontend/discourse/admin/components/upsert-category/moderation.gjs:295` | `combo-box` | core admin |
| `frontend/discourse/admin/components/webhook-events.gjs:219` | `combo-box` | core admin |
| `frontend/discourse/admin/templates/admin-logs/staff-action-logs.gjs:78` | `combo-box` | core admin |
| `frontend/discourse/admin/templates/admin-search-logs/index.gjs:14` | `combo-box` | core admin |
| `frontend/discourse/admin/templates/admin-search-logs/term.gjs:22` | `combo-box` | core admin |
| `frontend/discourse/admin/templates/admin-user/index.gjs:499` | `combo-box` | core admin |
| `frontend/discourse/admin/templates/admin-user/index.gjs:770` | `combo-box` | core admin |
| `frontend/discourse/app/components/group-list.gjs:77` | `combo-box` | core app |
| `frontend/discourse/app/components/groups-form-interaction-fields.gjs:68` | `combo-box` | core app |
| `frontend/discourse/app/components/groups-form-interaction-fields.gjs:81` | `combo-box` | core app |
| `frontend/discourse/app/components/groups-form-membership-fields.gjs:266` | `combo-box` | core app |
| `frontend/discourse/app/components/groups-form-membership-fields.gjs:288` | `combo-box` | core app |
| `frontend/discourse/app/components/groups-form-membership-fields.gjs:396` | `combo-box` | core app |
| `frontend/discourse/app/components/modal/bookmark.gjs:413` | `combo-box` | core app |
| `frontend/discourse/app/components/modal/edit-slow-mode.gjs:208` | `combo-box` | core app |
| `frontend/discourse/app/components/modal/revise-and-reject-post-reviewable.gjs:96` | `combo-box` | core app |
| `frontend/discourse/app/components/review-filters.gjs:23` | `combo-box` | core app |
| `frontend/discourse/app/components/review-filters.gjs:34` | `combo-box` | core app |
| `frontend/discourse/app/components/review-filters.gjs:87` | `combo-box` | core app |
| `frontend/discourse/app/components/review-filters.gjs:99` | `combo-box` | core app |
| `frontend/discourse/app/components/review-filters.gjs:232` | `combo-box` | core app |
| `frontend/discourse/app/components/search-advanced-options.gjs:950` | `multi-select` | core app |
| `frontend/discourse/app/components/search-advanced-options.gjs:968` | `combo-box` | core app |
| `frontend/discourse/app/components/search-advanced-options.gjs:1024` | `combo-box` | core app |
| `frontend/discourse/app/components/user-fields/dropdown.gjs:20` | `combo-box` | core app |
| `frontend/discourse/app/components/user-fields/multiselect.gjs:20` | `multi-select` | core app |
| `frontend/discourse/app/components/user-notification-schedule-day.gjs:10` | `combo-box` | core app |
| `frontend/discourse/app/components/user-notification-schedule-day.gjs:20` | `combo-box` | core app |
| `frontend/discourse/app/templates/full-page-search.gjs:210` | `combo-box` | core app |
| `frontend/discourse/app/templates/review/settings.gjs:17` | `combo-box` | core app |
| `frontend/discourse/app/templates/users.gjs:84` | `combo-box` | core app |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-choices-field.gjs:22` | `multi-select` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-choices-field.gjs:33` | `combo-box` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-custom-field.gjs:21` | `combo-box` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-custom-fields.gjs:22` | `multi-select` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-period-field.gjs:74` | `combo-box` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-text-list-field.gjs:14` | `multi-select` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-trust-levels-field.gjs:27` | `multi-select` | plugin automation |
| `plugins/automation/admin/assets/javascripts/admin/components/fields/da-user-profile-field.gjs:24` | `multi-select` | plugin automation |
| `plugins/automation/admin/assets/javascripts/discourse/templates/admin-plugins/show/automation/edit.gjs:72` | `combo-box` | plugin automation |
| `plugins/automation/admin/assets/javascripts/discourse/templates/admin-plugins/show/automation/edit.gjs:104` | `combo-box` | plugin automation |
| `plugins/boards/assets/javascripts/discourse/components/modal/boards-column-settings.gjs:237` | `combo-box` | plugin boards |
| `plugins/boards/assets/javascripts/discourse/components/modal/boards-column-settings.gjs:291` | `combo-box` | plugin boards |
| `plugins/boards/assets/javascripts/discourse/components/modal/boards-column-settings.gjs:343` | `combo-box` | plugin boards |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-default-llm-selector.gjs:107` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-external-agent-editor.gjs:275` | `combo-box (local subclass at :46)` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-spam.gjs:283` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-spam.gjs:308` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-spam.gjs:325` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-usage.gjs:662` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-usage.gjs:670` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/assets/javascripts/discourse/components/ai-llm-selector.gjs:5` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/assets/javascripts/discourse/components/ai-quota-duration-selector.gjs:88` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/assets/javascripts/discourse/components/ai-secret-selector.gjs:52` | `combo-box` | plugin discourse-ai |
| `plugins/discourse-ai/assets/javascripts/discourse/components/ai-tool-selector.gjs:5` | `multi-select` | plugin discourse-ai |
| `plugins/discourse-assign/assets/javascripts/discourse/components/assignment.gjs:126` | `combo-box` | plugin discourse-assign |
| `plugins/discourse-assign/assets/javascripts/discourse/components/topic-assignments.gjs:35` | `combo-box` | plugin discourse-assign |
| `plugins/discourse-assign/assets/javascripts/discourse/connectors/groups-interaction-custom-options/assignable-interaction-fields.gjs:37` | `combo-box` | plugin discourse-assign |
| `plugins/discourse-cakeday/assets/javascripts/discourse/connectors/user-custom-preferences/user-date-of-birth-input.gjs:64` | `combo-box` | plugin discourse-cakeday |
| `plugins/discourse-cakeday/assets/javascripts/discourse/connectors/user-custom-preferences/user-date-of-birth-input.gjs:74` | `combo-box` | plugin discourse-cakeday |
| `plugins/discourse-cakeday/assets/javascripts/discourse/templates/cakeday/anniversaries/all.gjs:16` | `combo-box` | plugin discourse-cakeday |
| `plugins/discourse-cakeday/assets/javascripts/discourse/templates/cakeday/birthdays/all.gjs:16` | `combo-box` | plugin discourse-cakeday |
| `plugins/discourse-chat-integration/admin/assets/javascripts/discourse/components/modal/edit-rule.gjs:133` | `combo-box` | plugin discourse-chat-integration |
| `plugins/discourse-chat-integration/admin/assets/javascripts/discourse/components/modal/edit-rule.gjs:151` | `combo-box` | plugin discourse-chat-integration |
| `plugins/discourse-chat-integration/admin/assets/javascripts/discourse/components/modal/edit-rule.gjs:203` | `combo-box` | plugin discourse-chat-integration |
| `plugins/discourse-events/assets/javascripts/discourse/components/modal/post-event-bulk-invite.gjs:237` | `combo-box` | plugin discourse-events |
| `plugins/discourse-local-dates/assets/javascripts/discourse/components/modal/local-dates-create.gjs:577` | `combo-box` | plugin discourse-local-dates |
| `plugins/discourse-local-dates/assets/javascripts/discourse/components/modal/local-dates-create.gjs:598` | `multi-select` | plugin discourse-local-dates |
| `plugins/discourse-patreon/admin/assets/javascripts/discourse/templates/admin-plugins/show/patreon-filters.gjs:65` | `combo-box` | plugin discourse-patreon |
| `plugins/discourse-policy/assets/javascripts/discourse/components/policy-reminder-input.gjs:17` | `combo-box` | plugin discourse-policy |
| `plugins/discourse-solved/assets/javascripts/discourse/connectors/bread-crumbs-right/solved-status-filter.gjs:68` | `combo-box` | plugin discourse-solved |
| `plugins/discourse-subscriptions/admin/assets/javascripts/discourse/templates/admin-plugins/show/discourse-subscriptions-products/show/plans/show.gjs:51` | `combo-box` | plugin discourse-subscriptions |
| `plugins/discourse-subscriptions/admin/assets/javascripts/discourse/templates/admin-plugins/show/discourse-subscriptions-products/show/plans/show.gjs:76` | `combo-box` | plugin discourse-subscriptions |
| `plugins/discourse-subscriptions/admin/assets/javascripts/discourse/templates/admin-plugins/show/discourse-subscriptions-products/show/plans/show.gjs:128` | `combo-box` | plugin discourse-subscriptions |
| `plugins/discourse-subscriptions/assets/javascripts/discourse/components/create-coupon-form.gjs:59` | `combo-box` | plugin discourse-subscriptions |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/actor-control.gjs:80` | `combo-box` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/combo-box.gjs:292` | `combo-box (local subclass at :17)` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/combo-box.gjs:315` | `combo-box (local subclass at :17)` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/credential.gjs:115` | `combo-box` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/data-table-column-select.gjs:75` | `combo-box` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/data-table-select.gjs:28` | `combo-box (local subclass at :17)` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/field-path-control.gjs:58` | `multi-select` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/field-path-control.gjs:68` | `combo-box` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/group-select.gjs:118` | `combo-box (local subclass at :17)` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/multi-combo-box.gjs:215` | `multi-select (local subclass at :16)` | plugin discourse-workflows |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/configurators/multi-input.gjs:31` | `multi-select` | plugin discourse-workflows |
| `plugins/poll/assets/javascripts/discourse/components/modal/poll-breakdown.gjs:154` | `combo-box` | plugin poll |
| `plugins/poll/assets/javascripts/discourse/components/modal/poll-ui-builder.gjs:722` | `combo-box` | plugin poll |
| `themes/concord/javascripts/discourse/components/modal/create-channel.gjs:172` | `combo-box` | theme concord |

## 5. Purpose-built pickers (select-kit subclasses): 13

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/admin/templates/admin-site-text/index.gjs:143` | `site-text-theme-selector` | core admin |
| `plugins/chat/admin/assets/javascripts/admin/components/chat-incoming-webhook-edit-form.gjs:119` | `chat-channel-chooser` | plugin chat |
| `plugins/chat/assets/javascripts/discourse/components/chat/modal/move-message-to-channel.gjs:88` | `chat-channel-chooser` | plugin chat |
| `plugins/discourse-adplugin/admin/assets/javascripts/admin/components/house-ad-form.gjs:257` | `house-ads-route-selector` | plugin discourse-adplugin |
| `plugins/discourse-adplugin/admin/assets/javascripts/admin/components/house-ads-list-setting.gjs:20` | `house-ads-chooser` | plugin discourse-adplugin |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-concept-editor.gjs:464` | `ai-concept-chooser` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/ai-logs.gjs:790` | `ai-log-feature-filter` | plugin discourse-ai |
| `plugins/discourse-ai/admin/assets/javascripts/discourse/components/modal/ai-concept-merge-modal.gjs:83` | `ai-concept-chooser` | plugin discourse-ai |
| `plugins/discourse-gamification/admin/assets/javascripts/admin/components/admin-edit-leaderboard.gjs:229` | `period-input` | plugin discourse-gamification |
| `plugins/discourse-subscriptions/assets/javascripts/discourse/templates/subscribe/show.gjs:62` | `subscribe-country-select` | plugin discourse-subscriptions |
| `plugins/discourse-subscriptions/assets/javascripts/discourse/templates/subscribe/show.gjs:96` | `subscribe-us-state-select` | plugin discourse-subscriptions |
| `plugins/discourse-subscriptions/assets/javascripts/discourse/templates/subscribe/show.gjs:101` | `subscribe-ca-province-select` | plugin discourse-subscriptions |
| `plugins/discourse-workflows/admin/assets/javascripts/admin/components/workflows/settings.gjs:86` | `error-workflow-chooser` | plugin discourse-workflows |

## 6. Setup wizard pickers: 1

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/app/static/wizard/components/fields/dropdown.gjs:151` | `color-palettes / font-selector / homepage-style-selector (chosen at :89-101; the flag switches only ComboBox, :105-109)` | core wizard |

## 8. Styleguide demos: 18

| Where | Renders | Area |
| --- | --- | --- |
| `plugins/chat/assets/javascripts/discourse/components/styleguide/chat-header-icon.gjs:118` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/categories-admin-dropdown.gjs:4` | `categories-admin-dropdown` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-clearable.gjs:23` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-filterable.gjs:16` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-none.gjs:23` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box.gjs:22` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/dropdown-select-box.gjs:12` | `dropdown-select-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/future-date-input-selector.gjs:5` | `future-date-input-selector` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/list-setting-name-property.gjs:4` | `list-setting` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/list-setting.gjs:4` | `list-setting` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/multi-select.gjs:11` | `multi-select` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/user-notifications-dropdown.gjs:9` | `user-notifications-dropdown` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/molecules/group-nav-pills.gjs:9` | `group-dropdown` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/molecules/topic-notifications-button.gjs:4` | `topic-notifications-button` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/organisms/navigation.gjs:14` | `categories-admin-dropdown` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/sections/organisms/modal.gjs:104` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/sections/organisms/modal.gjs:137` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/sections/organisms/more-topics.gjs:75` | `combo-box` | styleguide demos |
