import Component from "@glimmer/component";
import { get } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import {
  formatApiKeyExpiry,
  handleApiKeyError,
} from "discourse/admin/lib/api-keys";
import DMenu from "discourse/float-kit/components/d-menu";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

const SCOPE_ICONS = {
  global: "globe",
  read_only: "eye",
  granular: "bullseye",
};

const IP_ACCESS_ICONS = {
  blocked: "ban",
  any: "globe",
  restricted: "shield-halved",
};

export default class ApiKeyItem extends Component {
  @service router;
  @service siteSettings;

  get showRoute() {
    return adminPageRoute("adminApiKeys.show", [], this.siteSettings).route;
  }

  get scopeIcon() {
    return SCOPE_ICONS[this.args.apiKey.scope_mode];
  }

  get scopeName() {
    return i18n(`admin.api.scopes.${this.args.apiKey.scope_mode}`);
  }

  get ipAccessLabel() {
    const access = this.args.apiKey.ip_access;
    if (Object.hasOwn(IP_ACCESS_ICONS, access)) {
      return i18n(`admin.api_keys.ip_access.${access}`);
    }
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  @action
  async revokeKey(key) {
    try {
      await key.revoke();
      await this.dMenu.close();

      if (!this.isDestroying && this.args.filters?.uses_default) {
        await this.args.onRevoked?.();
      }
    } catch (error) {
      if (error?.name !== "TransitionAborted") {
        popupAjaxError(error);
      }
    }
  }

  @action
  async undoRevokeKey(key) {
    try {
      await key.undoRevoke({
        returnTo: "list",
        filters: this.args.filters,
      });
      await this.dMenu.close();
    } catch (error) {
      handleApiKeyError(error, this.router);
    }
  }

  @action
  edit() {
    transitionToAdminPage(
      this.router,
      this.siteSettings,
      "adminApiKeys.show",
      this.args.apiKey.id
    );
  }

  <template>
    <tr class="d-table__row">
      <td class="d-table__cell --overview key">
        {{#if @apiKey.shortDescription}}
          <LinkTo
            class="d-table__overview-name key-description"
            @model={{@apiKey.id}}
            @route={{this.showRoute}}
          >
            {{@apiKey.shortDescription}}
          </LinkTo>
        {{/if}}
        <div class="d-table__value-wrapper">
          {{@apiKey.truncatedKey}}
          {{#if @apiKey.revoked_at}}
            <div class="status-label --inactive">
              <div class="status-label-indicator"></div>
              <div class="status-label-text">
                {{i18n "admin.api.revoked"}}
              </div>
            </div>
          {{else if @apiKey.expired}}
            <div class="status-label --inactive">
              <div class="status-label-indicator"></div>
              <div class="status-label-text">
                {{i18n "admin.api.expired"}}
              </div>
            </div>
          {{/if}}
        </div>
      </td>
      <td class="d-table__cell --detail key-user">
        <div class="d-table__mobile-label">{{i18n "admin.api.user"}}</div>
        {{#if @apiKey.user}}
          <LinkTo
            @model={{@apiKey.user}}
            @route={{adminPageRouteName "adminUser"}}
          >
            {{dAvatar @apiKey.user imageSize="small"}}
          </LinkTo>
        {{else}}
          {{i18n "admin.api.all_users"}}
        {{/if}}
      </td>
      <td class="d-table__cell --detail key-scope">
        <div class="d-table__mobile-label">{{i18n "admin.api.scope"}}</div>
        <div class="d-table__value-wrapper">
          {{dIcon this.scopeIcon}}
          {{this.scopeName}}
        </div>
      </td>
      <td class="d-table__cell --detail key-ip-access">
        <div class="d-table__mobile-label">{{i18n
            "admin.api_keys.ip_access.title"
          }}</div>
        {{#if this.ipAccessLabel}}
          {{#if (eq @apiKey.ip_access "blocked")}}
            <div class="status-label --critical">
              <div class="status-label-indicator"></div>
              <div class="status-label-text">
                {{this.ipAccessLabel}}
              </div>
            </div>
          {{else}}
            <div class="d-table__value-wrapper">
              {{dIcon (get IP_ACCESS_ICONS @apiKey.ip_access)}}
              {{this.ipAccessLabel}}
            </div>
          {{/if}}
        {{/if}}
      </td>
      <td class="d-table__cell --detail key-created">
        <div class="d-table__mobile-label">{{i18n "admin.api.created"}}</div>
        <div class="d-table__value-wrapper">
          <LinkTo
            @model={{@apiKey.createdBy}}
            @route={{adminPageRouteName "adminUser"}}
          >
            {{dAvatar @apiKey.createdBy imageSize="small"}}
          </LinkTo>
          {{dFormatDate @apiKey.created_at}}
        </div>
      </td>
      <td class="d-table__cell --detail key-last-used">
        <div class="d-table__mobile-label">{{i18n "admin.api.last_used"}}</div>
        {{#if @apiKey.last_used_at}}
          {{dFormatDate @apiKey.last_used_at}}
        {{else}}
          {{i18n "admin.api.never_used"}}
        {{/if}}
      </td>
      <td class="d-table__cell --detail key-expires">
        <div class="d-table__mobile-label">{{i18n "admin.api.expires"}}</div>
        {{formatApiKeyExpiry @apiKey.expires_at "ll"}}
      </td>
      <td class="d-table__cell --controls key-controls">
        <div class="d-table__cell-actions">
          <DButton
            class="btn-default btn-small"
            @action={{this.edit}}
            @label="admin.api_keys.edit"
            @title="admin.api.show_details"
          />
          <DMenu
            @icon="ellipsis-vertical"
            @identifier="api_key-menu"
            @onRegisterApi={{this.onRegisterApi}}
            @title={{i18n "admin.config_areas.user_fields.more_options.title"}}
            @triggerClass="btn-default"
          >
            <:content>
              <DDropdownMenu as |dropdown|>
                {{#if @apiKey.revoked_at}}
                  <dropdown.item>
                    <DButton
                      @action={{fn this.undoRevokeKey @apiKey}}
                      @icon="arrow-rotate-left"
                      @label="admin.api_keys.undo_revoke"
                      @title="admin.api.undo_revoke"
                    />
                  </dropdown.item>
                {{else}}
                  <dropdown.item>
                    <DButton
                      class="btn-danger"
                      @action={{fn this.revokeKey @apiKey}}
                      @icon="xmark"
                      @label="admin.api_keys.revoke"
                      @title="admin.api.revoke"
                    />
                  </dropdown.item>
                {{/if}}
              </DDropdownMenu>
            </:content>
          </DMenu>
        </div>
      </td>
    </tr>
  </template>
}
