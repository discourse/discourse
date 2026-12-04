# Remaining select-kit renders (updated 2026-12-04)

Every place in core, its admin, the bundled plugins and the bundled themes where select-kit
still renders while `enable_new_select_controls` is on. First scanned on `select-kit-rework`
at `52b8524c0d2`, and updated as areas are converted. Tests and generated type declarations are out of scope.

## Totals

- **Still select-kit with the flag on:** 30 render sites. 22 are action menus, which have a plan
  of their own (decided 2026-12-04).
  The other 8 are styleguide demos: 3 of those same menus, and 5 demos of the old combo boxes that
  stay until cleanup, since their new versions have demos of their own.
- **Already switched:** the other 395 of the 425 sites first inventoried render select-kit only
  with the flag off.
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

## Action menus (`DropdownSelectBox` and its subclasses, to `DMenu`): 22

| Where | Renders | Area |
| --- | --- | --- |
| `frontend/discourse/admin/components/admin-new-bot-button.gjs:52` | `dropdown-select-box` | core admin |
| `frontend/discourse/admin/templates/admin-user/index.gjs:1148` | `dropdown-select-box` | core admin |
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

## Styleguide demos: 8

| Where | Renders | Area |
| --- | --- | --- |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/categories-admin-dropdown.gjs:4` | `categories-admin-dropdown` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-clearable.gjs:23` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-filterable.gjs:16` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box-none.gjs:23` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/combo-box.gjs:22` | `combo-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/dropdown-select-box.gjs:12` | `dropdown-select-box` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/atoms/dropdowns/multi-select.gjs:11` | `multi-select` | styleguide demos |
| `plugins/styleguide/assets/javascripts/discourse/components/examples/organisms/navigation.gjs:14` | `categories-admin-dropdown` | styleguide demos |
