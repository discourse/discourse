import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { concat } from "@ember/helper";
import { action, get } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import AdminFormRow from "discourse/admin/components/admin-form-row";
import ApiKeyIpFields from "discourse/admin/components/api-key-ip-fields";
import ApiKeyIpSummary from "discourse/admin/components/api-key-ip-summary";
import ApiKeyUrlsModal from "discourse/admin/components/modal/api-key-urls";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import {
  adminPageRoute,
  transitionToAdminPage,
} from "discourse/admin/lib/admin-detail-routes";
import {
  allowedIpsFor,
  ipAccess,
  ipFormData,
} from "discourse/admin/lib/api-key-ips";
import {
  formatApiKeyExpiry,
  handleApiKeyError,
} from "discourse/admin/lib/api-keys";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { deepEqual } from "discourse/lib/object";
import DButton from "discourse/ui-kit/d-button";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import dFormatDate from "discourse/ui-kit/helpers/d-format-date";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasApiKeysShow extends Component {
  @service dialog;
  @service modal;
  @service router;
  @service siteSettings;
  @service toasts;

  @tracked editingDescription = false;

  @tracked ipForm = null;
  @tracked savingIpAccess = false;
  newDescription = "";

  get listRoute() {
    return adminPageRoute("adminApiKeys.index", [], this.siteSettings);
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
      handleApiKeyError(error, this.router);
    }
  }

  @action
  async deleteKey(key) {
    try {
      await key.destroyRecord();
      transitionToAdminPage(
        this.router,
        this.siteSettings,
        "adminApiKeys.index"
      );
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
  editIpAccess() {
    const key = this.args.apiKey;
    this.ipForm = ipFormData(key.allowed_ips, key.allowed_ips_invalid);
  }

  @action
  cancelIpEdit() {
    this.ipForm = null;
  }

  @action
  isIpAccessUnchanged(data) {
    return (
      data.ipMode === this.ipForm.ipMode &&
      deepEqual(allowedIpsFor(data), allowedIpsFor(this.ipForm))
    );
  }

  @action
  async saveIpAccess(data) {
    if (this.savingIpAccess || this.isIpAccessUnchanged(data)) {
      return;
    }

    const key = this.args.apiKey;
    const allowedIps = [...allowedIpsFor(data)];
    const access = ipAccess(data, key.default_allowed_ips);
    const previous = key.allowed_ips_invalid
      ? "blocked"
      : ipAccess(this.ipForm, key.default_allowed_ips);
    let confirmation;
    if (access === "blocked" || (access === "any" && previous !== "any")) {
      confirmation = access;
    } else if (data.ipMode === "site" && this.ipForm.ipAddresses.length) {
      confirmation = "site";
    }
    this.savingIpAccess = true;
    try {
      if (confirmation) {
        const confirmed = await this.dialog.confirm({
          message: i18n(`admin.api.ip.confirm_${confirmation}`),
          confirmButtonLabel: `admin.api.ip.save_${confirmation}`,
          confirmButtonClass: "btn-danger",
        });
        if (!confirmed) {
          return;
        }
      }

      await key.save({ allowed_ips: allowedIps });
      this.cancelIpEdit();
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.api.ip.saved") },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.savingIpAccess = false;
    }
  }

  <template>
    <BackButton
      @label="admin.api_keys.back"
      @models={{this.listRoute.models}}
      @route={{this.listRoute.route}}
    />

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

      <AdminFormRow @label="admin.api.user">
        {{#if @apiKey.user}}
          <LinkTo
            @model={{@apiKey.user}}
            @route={{adminPageRouteName "adminUser"}}
          >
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

      <AdminFormRow @label="admin.api.expires">
        {{formatApiKeyExpiry @apiKey.expires_at}}
        {{#if @apiKey.expired}}
          ({{i18n "admin.api.expired"}})
        {{/if}}
      </AdminFormRow>

      <AdminFormRow
        class="api-key-show__allowed-ips-row"
        @label="admin.api.ip.title"
      >
        {{#if this.ipForm}}
          <Form
            class="api-key-show__ip-form"
            @commitOnSubmit={{false}}
            @data={{this.ipForm}}
            @onSubmit={{this.saveIpAccess}}
            as |form data|
          >
            <ApiKeyIpFields
              @data={{data}}
              @defaultInvalid={{@apiKey.default_allowed_ips_invalid}}
              @defaults={{@apiKey.default_allowed_ips}}
              @disabled={{this.savingIpAccess}}
              @editing={{true}}
              @form={{form}}
              @invalid={{@apiKey.allowed_ips_invalid}}
            />
            <form.Actions>
              <form.Submit
                @disabled={{this.isIpAccessUnchanged data}}
                @label="admin.api_keys.save"
              />
              <form.Button
                class="btn-default"
                @action={{this.cancelIpEdit}}
                @disabled={{this.savingIpAccess}}
                @label="admin.api_keys.cancel"
              />
            </form.Actions>
          </Form>
        {{else}}
          <div class="api-key-show__ip-access">
            <ApiKeyIpSummary
              @defaultInvalid={{@apiKey.default_allowed_ips_invalid}}
              @defaults={{@apiKey.default_allowed_ips}}
              @entries={{@apiKey.allowed_ips}}
              @invalid={{@apiKey.allowed_ips_invalid}}
            />
            <DButton
              class="btn-default"
              @action={{this.editIpAccess}}
              @label="admin.api_keys.edit"
            />
          </div>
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
