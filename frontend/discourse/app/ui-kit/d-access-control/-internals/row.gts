import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import type { ComponentLike } from "@glint/template";
import GroupLinkUntyped from "discourse/components/group-link";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { groupPath } from "discourse/lib/url";
import type Site from "discourse/models/site";
import DButton from "discourse/ui-kit/d-button";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import DUserLink from "discourse/ui-kit/d-user-link";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelectPermission from "discourse/ui-kit/select/recipes/permissions/d-select-permission";
import { i18n } from "discourse-i18n";

const GroupLink = GroupLinkUntyped as unknown as ComponentLike<{
  Args: { name: string; href: string };
  Element: HTMLAnchorElement;
  Blocks: { default: [] };
}>;

export const OWNER_PERMISSION = "owner";

interface AccessControlPermissionOption {
  id: string;
  name: string;
  description?: string;
}

interface DAccessControlRowSignature {
  Args: {
    /** Whether the editor can add and remove owners. */
    canManageOwners?: boolean;

    /** Whether the target is being created, before owners can be added here. */
    isNew?: boolean;

    /** Called when the menu selects a role. */
    onPermissionChange: (permission: string) => void;

    /** Updates whether the local grant also applies to children. */
    onPropagationChange?: (applyToChildren: boolean) => void;

    /** Removes the local grant. */
    onRemove: () => void;

    /** The ordinary roles available to this grantee. */
    permissionOptions: readonly AccessControlPermissionOption[];

    /** The displayed grant and the inherited grant it can replace. */
    row: {
      id: number;
      type: "group" | "user";
      permission: string;
      applyToChildren?: boolean;
      display_name?: string | null;
      username?: string | null;
      name?: string | null;
      avatar_template?: string | null;
      inherited: boolean;
      inheritedEntry?: {
        type: "group" | "user";
        inherited_from: string;
        inherited_from_url?: string | null;
        group_name?: string | null;
        display_name?: string | null;
      };
      mandatory: boolean;
      owner: boolean;
      permission_menu_disabled?: boolean;
    };

    /** The target's name in the Owner option description. */
    targetName?: string | null;
  };
}

export function ownerOption(
  target?: string | null
): AccessControlPermissionOption {
  return {
    id: OWNER_PERMISSION,
    name: i18n("access_control.manage.access_permission_owner"),
    description: target
      ? i18n("access_control.manage.access_permission_owner_description", {
          target,
        })
      : undefined,
  };
}

export default class DAccessControlRow extends Component<DAccessControlRowSignature> {
  @service declare site: Site;

  /** Saved grants omit the group's name, and the site only lists groups the viewer can see. */
  get groupName() {
    const { id, type } = this.args.row;
    return type === "group" ? this.site.groupsById[id]?.name : undefined;
  }

  get inheritedCaption() {
    const { inherited, inheritedEntry, mandatory, owner, type } = this.args.row;
    if (!inherited || !inheritedEntry || mandatory || owner) {
      return;
    }

    return {
      key:
        type === "user" && inheritedEntry.type === "group"
          ? "access_control.manage.inherited_via_group"
          : "access_control.manage.inherited_from",
      group: inheritedEntry.group_name ?? inheritedEntry.display_name,
      source: inheritedEntry.inherited_from,
      sourceUrl: inheritedEntry.inherited_from_url,
    };
  }

  get menuOptions() {
    const { row, canManageOwners, isNew, targetName } = this.args;
    const owner = ownerOption(targetName);

    if (row.owner) {
      return [owner];
    }

    return row.type === "user" && canManageOwners && !isNew
      ? [...this.args.permissionOptions, owner]
      : this.args.permissionOptions;
  }

  /** Removing this local grant reveals the inherited one it overrides. */
  get overridesInherited() {
    const { inheritedEntry, owner } = this.args.row;
    return Boolean(inheritedEntry) && !owner;
  }

  get menuTexts() {
    const { display_name } = this.args.row;
    const texts = {
      ariaLabel: i18n("access_control.manage.grantee_permission", {
        name: display_name,
      }),
    };

    if (!this.overridesInherited) {
      return texts;
    }

    return {
      ...texts,
      removeLabel: i18n("access_control.manage.use_inherited_setting"),
      removeDescription: i18n(
        "access_control.manage.use_inherited_setting_description"
      ),
    };
  }

  /** An inherited grant has no local grant to remove. */
  get onRemove() {
    const { row, canManageOwners, onRemove } = this.args;
    const removable = row.owner ? canManageOwners : !row.inherited;
    return removable ? onRemove : undefined;
  }

  /** With the children column, removing has its own button instead of a menu option. */
  get onMenuRemove() {
    return this.args.onPropagationChange ? undefined : this.onRemove;
  }

  get onButtonRemove() {
    const { onPropagationChange, row } = this.args;
    return onPropagationChange && !row.permission_menu_disabled
      ? this.onRemove
      : undefined;
  }

  get showPropagation() {
    const { row, onPropagationChange } = this.args;
    return onPropagationChange && !row.owner;
  }

  get propagationLocked() {
    return this.args.row.inherited || this.args.row.mandatory;
  }

  @action
  onPropagationChange(event: Event) {
    if (event.target instanceof HTMLInputElement) {
      this.args.onPropagationChange?.(event.target.checked);
    }
  }

  <template>
    <div
      class={{dConcatClass
        "d-access-control__row"
        (if (eq @row.type "user") "--user" "--group")
        (if @row.mandatory "--mandatory")
        (if @row.owner "--owner")
        (if @row.inherited "--inherited")
      }}
      data-row-id={{@row.id}}
      data-row-type={{@row.type}}
    >
      <span class="d-access-control__item">
        <span class="d-access-control__item-icon">
          {{#if (eq @row.type "user")}}
            {{dAvatar @row imageSize="small"}}
          {{/if}}
          {{#if (eq @row.type "group")}}
            {{dIcon "user-group"}}
          {{/if}}
        </span>
        <span class="d-access-control__item-name">
          {{#if this.groupName}}
            <GroupLink
              @href={{groupPath this.groupName}}
              @name={{this.groupName}}
            >{{@row.display_name}}</GroupLink>
          {{else if @row.username}}
            <DUserLink
              @username={{@row.username}}
            >{{@row.display_name}}</DUserLink>
          {{else}}
            {{! The permission select is named after the grantee; read beside it,
              the visible name made VoiceOver say it twice. }}
            <span aria-hidden="true">{{@row.display_name}}</span>
          {{/if}}
          {{#let this.inheritedCaption as |caption|}}
            {{#if caption}}
              <small class="d-access-control__inheritance-source">
                <DInterpolatedTranslation
                  @key={{caption.key}}
                  @options={{hash group=caption.group}}
                  as |Placeholder|
                >
                  <Placeholder @name="source">
                    {{#if caption.sourceUrl}}
                      <a href={{caption.sourceUrl}}>{{caption.source}}</a>
                    {{else}}
                      {{caption.source}}
                    {{/if}}
                  </Placeholder>
                </DInterpolatedTranslation>
              </small>
            {{/if}}
          {{/let}}
          {{#if @row.mandatory}}
            <DTooltip
              @content={{i18n
                "access_control.manage.mandatory_acl_tooltip"
                name=@row.display_name
              }}
            >
              <:trigger>
                <span class="d-access-control__tooltip">{{dIcon "lock"}}
                  {{i18n "access_control.manage.mandatory"}}
                </span>
              </:trigger>
            </DTooltip>
          {{/if}}
        </span>
      </span>
      <DSelectPermission
        class="d-access-control__permission"
        data-permission={{@row.permission}}
        @disabled={{@row.permission_menu_disabled}}
        @onChange={{@onPermissionChange}}
        @onRemove={{this.onMenuRemove}}
        @options={{this.menuOptions}}
        @texts={{this.menuTexts}}
        @value={{@row.permission}}
      />
      {{#if this.showPropagation}}
        <input
          aria-label={{i18n
            "access_control.manage.propagate_grant"
            name=@row.display_name
          }}
          checked={{@row.applyToChildren}}
          class="d-access-control__grant-propagation"
          disabled={{this.propagationLocked}}
          indeterminate={{this.propagationLocked}}
          type="checkbox"
          {{on "change" this.onPropagationChange}}
        />
      {{/if}}
      {{#if this.onButtonRemove}}
        <DButton
          class={{dConcatClass
            "btn-transparent"
            (unless this.overridesInherited "--danger")
            "d-access-control__remove"
          }}
          @action={{this.onButtonRemove}}
          @icon={{if this.overridesInherited "arrow-rotate-left" "trash-can"}}
          @translatedTitle={{i18n
            (if
              this.overridesInherited
              "access_control.manage.use_inherited_setting_for"
              "access_control.manage.remove_grantee"
            )
            name=@row.display_name
          }}
        />
      {{/if}}
    </div>
  </template>
}
