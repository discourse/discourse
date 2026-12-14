import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "discourse/lib/service";
import { isNone } from "@ember/utils";
import UpsertCategoryPermissionRow from "discourse/admin/components/upsert-category/permission-row";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import { AUTO_GROUPS } from "discourse/lib/constants";
import Category from "discourse/models/category";
import PermissionType from "discourse/models/permission-type";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";
import SiteService from "discourse/services/site";

export default class UpsertCategorySecurity extends Component {
  @service(() => SiteService) site;

  get permissions() {
    return (
      this.args.transientData?.permissions ?? this.args.category.permissions
    );
  }

  get parentCategoryId() {
    return (
      this.args.transientData?.parent_category_id ??
      this.args.category.parent_category_id
    );
  }

  get parentCategory() {
    const parentId = this.parentCategoryId;
    if (!parentId) {
      return null;
    }
    return Category.findById(parentId);
  }

  get parentPermissions() {
    const parent = this.parentCategory;
    if (!parent) {
      return null;
    }
    // Try permissions first (set up by setupGroupsAndPermissions),
    // fall back to group_permissions (raw data from server)
    return parent.permissions?.length
      ? parent.permissions
      : parent.group_permissions;
  }

  get isParentRestricted() {
    const parentPerms = this.parentPermissions;
    if (!parentPerms?.length) {
      return false;
    }

    return !parentPerms.some((p) =>
      [AUTO_GROUPS.everyone.id, AUTO_GROUPS.logged_in_users.id].includes(
        p.group_id
      )
    );
  }

  get availableGroups() {
    const permissions = this.permissions || [];
    const permissionGroupIds = new Set(permissions.map((p) => p.group_id));

    let groups = (
      this.args.category.permission_groups ?? this.site.groups
    ).filter(
      (group) =>
        group.id !== AUTO_GROUPS.anonymous_users.id &&
        !permissionGroupIds.has(group.id)
    );

    if (
      this.parentPermissions?.some(
        (permission) => permission.group_id === AUTO_GROUPS.logged_in_users.id
      ) &&
      !this.parentPermissions.some(
        (permission) => permission.group_id === AUTO_GROUPS.everyone.id
      )
    ) {
      groups = groups.filter((group) => group.id !== AUTO_GROUPS.everyone.id);
    }

    if (this.isParentRestricted) {
      const parentGroupIds = new Set(
        this.parentPermissions.map((p) => p.group_id)
      );
      groups = groups.filter((g) => parentGroupIds.has(g.id));
    }

    return groups;
  }

  get hasAvailableGroups() {
    return this.availableGroups.length > 0;
  }

  get allParentGroupsUsed() {
    return this.isParentRestricted && !this.hasAvailableGroups;
  }

  get everyonePermission() {
    return this.permissions?.find(
      (p) => p.group_id === AUTO_GROUPS.everyone.id
    );
  }

  get everyoneAccessMessageKey() {
    const permissionType = this.everyonePermission?.permission_type;
    if (permissionType === PermissionType.FULL) {
      return "category.permissions.everyone_full_access";
    } else if (permissionType === PermissionType.CREATE_POST) {
      return "category.permissions.everyone_reply_access";
    } else {
      return "category.permissions.everyone_see_access";
    }
  }

  get minimumPermission() {
    return this.everyonePermission?.permission_type ?? PermissionType.READONLY;
  }

  get canRemoveAllPermissions() {
    return (this.permissions?.length ?? 0) >= 3;
  }

  @action
  onSelectGroup(groupId) {
    const newPermissions = [
      ...(this.permissions || []),
      {
        group_name: this.availableGroups.find((group) => group.id === groupId)
          ?.name,
        group_id: groupId,
        permission_type: this.minimumPermission,
      },
    ];
    this.#setFormPermissions(newPermissions);
  }

  @action
  onSecurityAddGroupSet(value) {
    if (isNone(value)) {
      return;
    }

    const groupId = typeof value === "string" ? parseInt(value, 10) : value;
    this.onSelectGroup(Number.isNaN(groupId) ? value : groupId);
  }

  @action
  onRemovePermission(groupId) {
    const newPermissions = (this.permissions || []).filter(
      (p) => p.group_id !== groupId
    );
    this.#setFormPermissions(newPermissions);
  }

  @action
  onRemoveAllPermissions() {
    this.#setFormPermissions([]);
  }

  @action
  onUpdatePermission(groupId, permissionType) {
    const newPermissions = (this.permissions || []).map((p) =>
      p.group_id === groupId ? { ...p, permission_type: permissionType } : p
    );
    this.#setFormPermissions(newPermissions);
  }

  @action
  onChangeEveryonePermission(everyonePermissionType) {
    const newPermissions = (this.permissions || []).map((permission) => {
      if (permission.group_id === AUTO_GROUPS.everyone.id) {
        return permission;
      }

      if (everyonePermissionType < permission.permission_type) {
        return { ...permission, permission_type: everyonePermissionType };
      }

      return permission;
    });
    this.#setFormPermissions(newPermissions);
  }

  #setFormPermissions(permissions) {
    this.args.form.set("permissions", permissions);
  }

  <template>
    {{#if @category.is_special}}
      {{#if @category.isUncategorizedCategory}}
        <@form.Alert @type="warning">
          {{i18n "category.uncategorized_security_warning"}}
        </@form.Alert>
      {{else}}
        <@form.Alert @type="warning">
          {{i18n "category.special_warning"}}
        </@form.Alert>
      {{/if}}
    {{/if}}

    {{#if this.allParentGroupsUsed}}
      <@form.Alert @type="warning">
        {{i18n "category.permissions.all_parent_groups_used"}}
      </@form.Alert>
    {{/if}}

    {{#unless @category.is_special}}
      <@form.Alert @type="warning">
        {{#if this.everyonePermission}}
          {{i18n
            this.everyoneAccessMessageKey
            everyone_group=this.everyonePermission.group_name
          }}
        {{else}}
          {{i18n "category.permissions.specific_groups_have_access"}}
        {{/if}}
      </@form.Alert>

      <@form.Container @format="full">
        <div class="category-permissions-table">
          <div class="permission-row row-header">
            <span class="group-name">{{i18n
                "category.permissions.group"
              }}</span>
            <span class="options">
              <span class="cell">{{i18n "category.permissions.see"}}</span>
              <span class="cell">{{i18n "category.permissions.reply"}}</span>
              <span class="cell">{{i18n "category.permissions.create"}}</span>
              <span class="cell"></span>
            </span>
          </div>
          {{#each this.permissions key="group_id" as |p|}}
            <UpsertCategoryPermissionRow
              @everyonePermission={{this.everyonePermission}}
              @groupId={{p.group_id}}
              @groupName={{p.group_name}}
              @onChangeEveryonePermission={{this.onChangeEveryonePermission}}
              @onRemovePermission={{this.onRemovePermission}}
              @onUpdatePermission={{this.onUpdatePermission}}
              @type={{p.permission_type}}
            />
          {{/each}}

          {{#unless this.permissions}}
            <div class="permission-row row-empty">
              {{i18n "category.permissions.no_groups_selected"}}
            </div>
          {{/unless}}
          {{#if (or this.hasAvailableGroups this.canRemoveAllPermissions)}}
            <PluginOutlet
              @defaultGlimmer={{true}}
              @name="category-security-permissions-add-group"
              @outletArgs={{lazyHash
                category=@category
                availableGroups=this.availableGroups
                onSelectGroup=this.onSelectGroup
                canRemoveAllPermissions=this.canRemoveAllPermissions
                onRemoveAllPermissions=this.onRemoveAllPermissions
              }}
            >
              <div class="add-group">
                {{#if this.hasAvailableGroups}}
                  <span class="group-name">
                    <@form.Field
                      @format="max"
                      @name="security_add_group_id"
                      @onSet={{this.onSecurityAddGroupSet}}
                      @showTitle={{false}}
                      @title={{i18n "category.security_add_group"}}
                      @type="select"
                      as |field|
                    >
                      <field.Control
                        class="available-groups"
                        @nonePlaceholder={{i18n "category.security_add_group"}}
                        as |select|
                      >
                        {{#each this.availableGroups as |group|}}
                          <select.Option
                            @value={{group.id}}
                          >{{group.name}}</select.Option>
                        {{/each}}
                      </field.Control>
                    </@form.Field>
                  </span>
                {{/if}}
                {{#if this.canRemoveAllPermissions}}
                  <DButton
                    class="btn-default remove-all-permissions"
                    @action={{this.onRemoveAllPermissions}}
                    @label="category.permissions.remove_all"
                  />
                {{/if}}
              </div>
            </PluginOutlet>
          {{/if}}
        </div>

      </@form.Container>
    {{/unless}}

    <PluginOutlet
      @name="category-custom-security"
      @outletArgs={{lazyHash category=@category form=@form}}
    />
  </template>
}
