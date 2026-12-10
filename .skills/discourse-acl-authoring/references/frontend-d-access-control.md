# DAccessControl Frontend Usage

Use this reference when adding or reviewing UI that lets users edit ACLs.

## Component Contract

Import:

```gjs
import DAccessControl from "discourse/ui-kit/d-access-control";
```

Basic usage:

```gjs
<DAccessControl
  @groups={{this.site.groups}}
  @acl={{field.value}}
  @aclTarget={{this.aclTarget}}
  @onChange={{this.aclChanged}}
  @transformPermissionOptions={{this.transformPermissionOptions}}
/>
```

Arguments:

- `@groups`: group records available for selection. Each group should have `id`, `name`, `full_name`, and `automatic`.
- `@acl`: flattened ACL entries from the backend or form state. The backend can emit group and user entries, and this component can add groups from the preloaded `@groups` list plus user/group search results from the ACL grantee search endpoint.
- `@onChange`: called with the next flattened ACL array when the user adds/removes/changes a row.
- `@aclTarget`: optional object with `type`, `id`, and `name`. `type` identifies the registered Ruby target class, `id` identifies an existing target when present, and `name` is used in validation copy. The component uses `type` to load mandatory and banned ACL metadata.
- `@isNew`: prevents ordinary user rows from being promoted to owners during target creation. Initial ownership remains the responsibility of the create service.
- `@transformPermissionOptions`: optional callback to customize default permission labels/descriptions or add target-specific permissions whose IDs are declared in the target's server-side `ACL_PERMISSIONS`.

Example target descriptor:

```js
get aclTarget() {
  return {
    type: "Plugin::Target",
    id: this.args.model.target?.id,
    name: i18n("plugin.target.name"),
  };
}
```

`@aclTarget.type` must be the Ruby class name resolved through `Site.access_control_target_classes`. It is also used to index mandatory and banned site metadata, which is keyed by `target_class.acl_target_key`. Keep the default `acl_target_key` when using this component: a custom key cannot currently satisfy both class lookup during evaluation and frontend metadata lookup.

## Controlled Component Behavior

`DAccessControl` is controlled by its parent. It calls `@onChange(nextAcl)` on user actions, and the parent must write the returned array back into form state.

Example:

```js
@action
aclChanged(acl) {
  this.formApi.set("acl", acl);
}
```

Mandatory ACL rows are injected for display from `this.site.access_control`. The component does not call `@onChange` during render when it injects mandatory rows. Backend saves must still call `AccessControlList::Apply` with the submitted ACL array so mandatory entries are injected server-side too.

Banned ACL rows are also read from `this.site.access_control`. The component filters matching permission options for the row's grantee by comparing `permission`, `type`, and `id`. This is only a UX guard; backend saves must still go through `AccessControlList::Apply`, which rejects banned entries.

## Permission Options

Default permissions:

- `view`, level 1
- `edit`, level 2
- `remove`, appended as a destructive option

Use `@transformPermissionOptions` for domain-specific copy or added permissions:

```js
@action
transformPermissionOptions(options) {
  const viewOption = options.find((option) => option.id === "view");
  viewOption.description = i18n("plugin.target.permission_view_description");

  options.push({
    id: "manage",
    level: 3,
    name: i18n("plugin.target.permission_manager"),
    description: i18n("plugin.target.permission_manager_description"),
  });

  return options;
}
```

Every permission option added by `transformPermissionOptions(options)` must have an `id` that exactly matches a string in the target's server-side `ACL_PERMISSIONS.values`. For the example above, the target must declare `ACL_PERMISSIONS = Acl::Permissions.new(:view, :edit, :manage)`. Adding an option in JavaScript does not register a permission on the server: `AccessControlList::Apply` rejects unsupported IDs before changing ACL rows. The `remove` option is a UI action that deletes a grant, not a persisted permission, so do not add it to `ACL_PERMISSIONS`.

Keep permission copy aligned with backend semantics. If a displayed `manage` role also requires a global site setting or staff gate, make that clear in the surrounding UI or choose a different label.

Target-specific options added via `@transformPermissionOptions` can still be banned for individual grantees. For example, a target may add `manage` and then define `banned_acl` entries that remove `edit` and `manage` from the `anonymous_users` auto group.

## Row Behavior

- Rows are sorted with mandatory rows first, owner rows second, then regular groups and users.
- Owner rows do not display the mandatory badge. Their permission control is enabled only when `@canManageOwners` is true.
- Mandatory rows show a lock icon, are styled with `--mandatory`, and have their permission select disabled.
- A mandatory ACL replaces an existing row for the same type/id in the component's display list.
- Banned permissions are filtered per row only when the banned entry's `type`, `id`, and `permission` match the row.
- The remove action remains available unless the row is mandatory, except authorized owner rows expose Remove.
- When `@canManageOwners` is true, user rows expose Owner unless `@isNew` is true, and owner rows expose only Owner and Remove. Group rows never expose Owner. Ownership still uses a dedicated save payload rather than `@transformPermissionOptions` or ordinary ACL params.
- Owner options use `@aclTarget.name` in their description, so consumers should provide a translated, sentence-compatible target name such as `board`.
- Submit the dedicated `owner_user_ids` payload only when editing an existing target and the actor can manage its owners. Omit it during ordinary edits by non-owners, and omit it during creation unless an admin is intentionally choosing the initial owner set. An empty owner array is still an ownership mutation, not "unchanged".
- Newly added regular groups default to `edit`.
- Read-only default auto groups (`anonymous_users`, `everyone`, `trust_level_0`) default to `view`.
- Already selected grantees are removed from the add-group chooser's preloaded and remote results.
- The add control uses `EmailGroupUserChooser` through a DAccessControl-specific wrapper. Preloaded group results preserve numeric group IDs in the ACL payload while displaying group names.
- Typed add-control searches call `/access-control/grantees/search`, which returns `{ users: [...], groups: [...] }` scoped to the current user's visible users/groups.
- User rows added from search keep `username`, `name`, and `avatar_template` on the ACL entry so the rendered row can pass them through `rowAsUser` to `dAvatar`.
- Group rows added from preloaded or remote results keep `name`, `flair_url`, `flair_bg_color`, and `flair_color` on the ACL entry so the rendered row can pass them to `DAvatarFlair`; groups without `flair_url` render the generic `user-group` icon.
- Row DOM metadata uses `data-row-type` and `data-row-id`; tests should not rely on the old `data-group-id` attribute.

The component is still group-first for preloaded data and mandatory ACL injection. Backend ACL rows can include `type: :user` entries and lookup helpers understand them, but mandatory user ACL display still needs explicit UI support if a target defines user mandatory entries.

## FormKit Integration

Prefer `DAccessControlField` instead of assembling a custom FormKit field directly:

```gjs
import DAccessControlField from "discourse/ui-kit/d-access-control-field";

<DAccessControlField
  @form={{form}}
  @title={{i18n "plugin.target.access"}}
  @description={{i18n "plugin.target.access_description"}}
  @aclTarget={{this.aclTarget}}
  @onChange={{this.aclChanged}}
  @onAccessLossConfirmed={{this.accessLossConfirmed}}
  @mustHavePermissions={{array "manage"}}
  @transformPermissionOptions={{this.transformPermissionOptions}}
/>
```

The wrapper owns a FormKit custom field named `acl` and supplies `site.groups` to `DAccessControl`. Its arguments are:

- `@form`: the contextual FormKit object.
- `@title` and `@description`: field metadata.
- `@aclTarget`: `{ type, id, name }`, passed through to `DAccessControl` and the evaluation request.
- `@onChange`: writes the controlled ACL value back to the parent form.
- `@onAccessLossConfirmed`: optional callback invoked after the current user confirms a warning that they will lose access. It receives `{ permissions }`, where `permissions` contains the target's configured `loss_warning_permissions` and is empty when the user will lose all access without a configured warning permission. Consumers can use this to defer route refreshes or reloads until their save succeeds.
- `@transformPermissionOptions`: passed through to `DAccessControl`.
- `@mustHavePermissions`: optional permission strings. At least one ACL entry must have one of them or the field adds a visible validation error.

Use `@mustHavePermissions` only for the separate invariant that at least one grantee must retain an allowed permission. It does not specifically protect the current actor. Omit it if removing the final `manage` grant is allowed after confirmation.

The parent still owns controlled state:

```js
@action
aclChanged(acl) {
  this.formApi.set("acl", acl);
}
```

On submission, the field posts the proposed ACL to `/access-control/evaluate.json`. If the current user would lose access or a configured `loss_warning_permissions` permission, it displays the server-provided confirmation message. Confirming allows submission. Cancelling calls FormKit's `preventSubmit()`; this skips commit and `@onSubmit` without showing an extra validation error.

Keep post-save lifecycle behavior in the consumer. For example, a modal can set a flag from `@onAccessLossConfirmed`, save through its FormKit `@onSubmit`, and pass the flag to its caller through `closeModal(data)`. The promise returned by `modal.show()` resolves with that data after the modal closes, at which point the caller can refresh or reload. Reset a previously set flag when `@onChange` receives another ACL draft, and never reload when confirmation is cancelled or the save fails.

`preventSubmit()` only affects the current validation pass. It does not roll back the edited ACL, mark the form invalid, or affect a later submission attempt.

Use low-level `DAccessControl` directly only when the surrounding UI is not a FormKit form or needs a materially different validation flow. Client validation and evaluation are UX safeguards; rely on server-side validation, authorization, and `AccessControlList::Apply` for enforcement.

## Inheritance

For a target that accepts inherited grants, `DAccessControl` fetches `/access-control/inherited.json` when it has a target ID. `AccessControlList::ListInherited` checks whether the current user can edit the child's ACL, and the lookup only shows ancestor sources they can see. Changing an inherited role adds a local grant. **Use inherited setting** removes the local override and reveals the inherited role again. The editor fetches inherited rows separately, so the controlled ACL contains only local entries.

Use `@inheritance={{true}}` on `DAccessControlField` to work with a form value shaped as `{ acl, apply_to_children }`. Initialise `acl` from the target's stored grants. Include `apply_to_children` for targets that can propagate grants and omit it for targets that only inherit. The site metadata and callback determine whether the checkbox is shown. When using `DAccessControl` directly, pass `@applyToChildren` and `@onApplyToChildrenChange` to control that checkbox.

On the server, [save the local grants and optional policy through `AccessControlList::Apply`](inheritance.md#saving-and-editing). Keep owner changes in the dedicated ownership argument.

## Testing

Core component tests live in `frontend/discourse/tests/integration/components/d-access-control-test.gjs`.

Row-specific permission menus, mandatory and owner display, and inheritance captions are covered in `frontend/discourse/tests/integration/components/d-access-control-row-test.gjs`.

Consumer tests should cover:

- target-specific permission options are present and their IDs match the server's `ACL_PERMISSIONS`
- `@aclTarget` renders mandatory rows from `site.access_control`
- `@aclTarget` filters banned permissions from `site.access_control` for the matching grantee only
- mandatory rows are locked and not duplicated
- mandatory rows precede owner rows; owner rows are user-only, have no mandatory badge, are locked without owner-management permission, are labelled Owner, and are unavailable as a selectable permission for other rows
- new targets do not offer Owner for ordinary user rows, even when the actor can manage owners
- creation and non-owner edit forms omit `owner_user_ids`, while authorized ownership edits submit the complete owner set
- `@onChange` updates parent/form state when the user changes a row
- default ACL construction for new records includes expected groups, if the consumer builds defaults
- selectors use `.d-access-control__row[data-row-type="group"][data-row-id="..."]` for row assertions

For `DAccessControlField` consumers, also cover required permissions, confirmation and cancellation of loss warnings, no visible error on cancellation, and the final save payload after confirmation.
