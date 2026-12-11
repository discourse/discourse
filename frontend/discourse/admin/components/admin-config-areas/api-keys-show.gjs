import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { concat } from "@ember/helper";
import { action, get } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminFormRow from "discourse/admin/components/admin-form-row";
import ApiKeyUrlsModal from "discourse/admin/components/modal/api-key-urls";
import { parseIpList } from "discourse/admin/lib/api-key-ips";
import BackButton from "discourse/components/back-button";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasApiKeysShow extends Component {
  @service modal;
  @service router;
  @service toasts;

  @tracked editingDescription = false;
  @tracked editingAllowedIps = false;

  newDescription = "";
  newAllowedIps = "";
  #initialAllowedIps = "";

  get allowedIpsText() {
    return (this.args.apiKey.allowed_ips || []).join(", ");
  }

  get hasAllowedIps() {
    return this.args.apiKey.allowed_ips?.length > 0;
  }

  get usesDefaultAllowedIps() {
    return (
      !this.editingAllowedIps &&
      !this.args.apiKey.allowed_ips_invalid &&
      !this.hasAllowedIps
    );
  }

  get defaultAllowedIpsText() {
    return (this.args.apiKey.default_allowed_ips || []).join(", ");
  }

  @action
  async revokeKey(key) {
    try {
      await key.revoke();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async undoRevokeKey(key) {
    try {
      await key.undoRevoke();
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async deleteKey(key) {
    try {
      await key.destroyRecord();
      this.router.transitionTo("adminApiKeys.index");
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async showURLs(urls) {
    await this.modal.show(ApiKeyUrlsModal, {
      model: { urls },
    });
  }

  @action
  toggleEditDescription() {
    this.editingDescription = !this.editingDescription;
    this.newDescription = this.args.apiKey.description;
  }

  @action
  async saveDescription() {
    try {
      await this.args.apiKey.save({ description: this.newDescription });
      this.editingDescription = false;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  setNewDescription(event) {
    this.newDescription = event.currentTarget.value;
  }

  @action
  toggleEditAllowedIps() {
    this.editingAllowedIps = !this.editingAllowedIps;
    this.newAllowedIps = (this.args.apiKey.allowed_ips || []).join(", ");
    this.#initialAllowedIps = this.newAllowedIps;
  }

  @action
  async saveAllowedIps() {
    // The prefill drops uncastable entries, so saving it unchanged could turn
    // a deny-all key into an unrestricted one.
    if (this.newAllowedIps === this.#initialAllowedIps) {
      this.editingAllowedIps = false;
      return;
    }

    const ips = parseIpList(this.newAllowedIps);
    // Widening a deny-all key must go through the explicit clear action.
    if (this.args.apiKey.allowed_ips_invalid && ips.length === 0) {
      this.toasts.error({
        data: { message: i18n("admin.api.allowed_ips_repair_help") },
      });
      return;
    }
    if (this.newAllowedIps.trim().length > 0 && ips.length === 0) {
      this.toasts.error({
        data: { message: i18n("admin.api.allowed_ips_no_valid_entries") },
      });
      return;
    }
    try {
      // RestModel#update applies the server-normalized entries from the
      // response, including refreshed default_allowed_ips.
      await this.args.apiKey.save({ allowed_ips: ips });
      this.editingAllowedIps = false;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  async clearAllowedIps() {
    try {
      await this.args.apiKey.save({ allowed_ips: [] });
      this.editingAllowedIps = false;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  setNewAllowedIps(event) {
    this.newAllowedIps = event.currentTarget.value;
  }

  <template>
    <BackButton @label="admin.api_keys.back" @route="adminApiKeys.index" />

    <div class="api-key api-key-show">
      <AdminFormRow @label="admin.api.key">
        {{@apiKey.truncatedKey}}
      </AdminFormRow>

      <AdminFormRow @label="admin.api.description">
        {{#if this.editingDescription}}
          <Input
            maxlength="255"
            name="description"
            placeholder={{i18n "admin.api.description_placeholder"}}
            @value={{@apiKey.description}}
            {{on "input" this.setNewDescription}}
          />
        {{else}}
          <span>
            {{if
              @apiKey.description
              @apiKey.description
              (i18n "admin.api.no_description")
            }}
          </span>
        {{/if}}

        <div class="controls">
          {{#if this.editingDescription}}
            <DButton
              class="btn-default"
              @action={{this.saveDescription}}
              @label="admin.api_keys.save"
            />
            <DButton
              class="btn-default"
              @action={{this.toggleEditDescription}}
              @label="admin.api_keys.cancel"
            />
          {{else}}
            <DButton
              class="btn-default"
              @action={{this.toggleEditDescription}}
              @label="admin.api_keys.edit"
            />
          {{/if}}
        </div>
      </AdminFormRow>

      <AdminFormRow
        class="api-key-show__allowed-ips-row"
        @label="admin.api.allowed_ips"
      >
        {{#if this.editingAllowedIps}}
          <Input
            name="allowed_ips"
            placeholder={{i18n "admin.api.allowed_ips_placeholder"}}
            @value={{this.newAllowedIps}}
            {{on "input" this.setNewAllowedIps}}
          />
          {{#if @apiKey.allowed_ips_invalid}}
            <div class="api-key-show__allowed-ips --invalid">
              {{i18n "admin.api.allowed_ips_invalid"}}
            </div>
            <div class="api-key-show__allowed-ips-help">
              {{i18n "admin.api.allowed_ips_repair_help"}}
            </div>
          {{else}}
            <div class="api-key-show__allowed-ips-help">
              {{i18n "admin.api.allowed_ips_edit_help"}}
            </div>
          {{/if}}
        {{else if @apiKey.allowed_ips_invalid}}
          <span class="api-key-show__allowed-ips --invalid">
            {{i18n "admin.api.allowed_ips_invalid"}}
          </span>
        {{else if this.hasAllowedIps}}
          <span class="api-key-show__allowed-ips">{{this.allowedIpsText}}</span>
          {{#if this.defaultAllowedIpsText}}
            <span class="api-key-show__allowed-ips-help">
              {{i18n
                "admin.api.allowed_ips_overrides_default"
                ips=this.defaultAllowedIpsText
              }}
            </span>
          {{/if}}
        {{else if @apiKey.default_allowed_ips_invalid}}
          <span class="api-key-show__allowed-ips --invalid">
            {{i18n "admin.api.default_allowed_ips_invalid"}}
          </span>
        {{else if this.defaultAllowedIpsText}}
          <span class="api-key-show__allowed-ips">
            {{i18n
              "admin.api.default_allowed_ips"
              ips=this.defaultAllowedIpsText
            }}
          </span>
        {{else}}
          <span class="api-key-show__allowed-ips">
            {{i18n "admin.api.no_ip_restriction"}}
          </span>
        {{/if}}

        {{#if this.usesDefaultAllowedIps}}
          <LinkTo
            class="api-key-show__default-allowed-ips-link"
            @model="all_results"
            @query={{hash filter="api_key_default_allowed_ips"}}
            @route="adminSiteSettingsCategory"
          >
            {{i18n "admin.api.edit_default_allowed_ips"}}
          </LinkTo>
        {{/if}}

        <div class="controls">
          {{#if this.editingAllowedIps}}
            <DButton
              class="btn-default"
              @action={{this.saveAllowedIps}}
              @label="admin.api_keys.save"
            />
            <DButton
              class="btn-default"
              @action={{this.toggleEditAllowedIps}}
              @label="admin.api_keys.cancel"
            />
            {{#if @apiKey.allowed_ips_invalid}}
              <DButton
                class="btn-danger api-key-show__clear-allowed-ips"
                @action={{this.clearAllowedIps}}
                @label="admin.api.clear_allowed_ips"
              />
            {{/if}}
          {{else}}
            <DButton
              class="btn-default"
              @action={{this.toggleEditAllowedIps}}
              @label="admin.api_keys.edit"
            />
          {{/if}}
        </div>
      </AdminFormRow>

      <AdminFormRow @label="admin.api.user">
        {{#if @apiKey.user}}
          <LinkTo @model={{@apiKey.user}} @route="adminUser">
            {{dAvatar @apiKey.user imageSize="small"}}
            {{@apiKey.user.username}}
          </LinkTo>
        {{else}}
          {{i18n "admin.api.all_users"}}
        {{/if}}
      </AdminFormRow>

      <AdminFormRow @label="admin.api.created">
        {{dFormatDate @apiKey.created_at leaveAgo="true"}}
      </AdminFormRow>

      <AdminFormRow @label="admin.api.updated">
        {{dFormatDate @apiKey.updated_at leaveAgo="true"}}
      </AdminFormRow>

      <AdminFormRow @label="admin.api.last_used">
        {{#if @apiKey.last_used_at}}
          {{dFormatDate @apiKey.last_used_at leaveAgo="true"}}
        {{else}}
          {{i18n "admin.api.never_used"}}
        {{/if}}
      </AdminFormRow>

      <AdminFormRow @label="admin.api.revoked">
        {{#if @apiKey.revoked_at}}
          {{dFormatDate @apiKey.revoked_at leaveAgo="true"}}
        {{else}}
          <span>{{i18n "no_value"}}</span>
        {{/if}}
        <div class="controls">
          {{#if @apiKey.revoked_at}}
            <DButton
              class="btn-default"
              @action={{fn this.undoRevokeKey @apiKey}}
              @label="admin.api.undo_revoke"
            />
            <DButton
              class="btn-danger"
              @action={{fn this.deleteKey @apiKey}}
              @label="admin.api.delete"
            />
          {{else}}
            <DButton
              class="btn-danger"
              @action={{fn this.revokeKey @apiKey}}
              @label="admin.api.revoke"
            />
          {{/if}}
        </div>
      </AdminFormRow>

      {{#if @apiKey.api_key_scopes.length}}
        <h2 class="scopes-title">{{i18n "admin.api.scopes.title"}}</h2>

        <table class="scopes-table grid">
          <thead>
            <tr>
              <td>{{i18n "admin.api.scopes.resource"}}</td>
              <td>{{i18n "admin.api.scopes.action"}}</td>
              <td>{{i18n "admin.api.scopes.allowed_urls"}}</td>
              <td>{{i18n "admin.api.scopes.allowed_parameters"}}</td>
            </tr>
          </thead>
          <tbody>
            {{#each @apiKey.api_key_scopes as |scope|}}
              <tr>
                <td>{{scope.resource}}</td>
                <td>
                  {{scope.action}}
                  <DTooltip
                    class="scope-tooltip"
                    @content={{i18n
                      (concat
                        "admin.api.scopes.descriptions."
                        scope.resource
                        "."
                        scope.key
                      )
                    }}
                    @icon="circle-question"
                  />
                </td>
                <td>
                  <DButton
                    class="btn-info"
                    @action={{fn this.showURLs scope.urls}}
                    @icon="link"
                  />
                </td>
                <td>
                  {{#each scope.parameters as |p|}}
                    <div>
                      <b>{{p}}:</b>
                      {{#if scope.allowed_parameters}}
                        {{#if (get scope.allowed_parameters p)}}
                          {{get scope.allowed_parameters p}}
                        {{else}}
                          {{i18n "admin.api.scopes.any_parameter"}}
                        {{/if}}
                      {{else}}
                        {{i18n "admin.api.scopes.any_parameter"}}
                      {{/if}}
                    </div>
                  {{/each}}
                </td>
              </tr>
            {{/each}}
          </tbody>
        </table>
      {{/if}}
    </div>
  </template>
}
