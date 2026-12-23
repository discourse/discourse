import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ApiKeyIpFields from "discourse/admin/components/api-key-ip-fields";
import ApiKeyScopeFields from "discourse/admin/components/api-key-scope-fields";
import GeneratedApiKey from "discourse/admin/components/generated-api-key";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";
import { allowedIpsFor, ipFormData } from "discourse/admin/lib/api-key-ips";
import {
  buildScopesFormData,
  loadApiKeyScopes,
  scopesPayload,
  validateGranularScopes,
} from "discourse/admin/lib/api-key-scopes";
import { handleApiKeyError } from "discourse/admin/lib/api-keys";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSection from "discourse/ui-kit/d-conditional-loading-section";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

/** @import { ApiKeyScopeDefinition } from "discourse/admin/lib/api-key-scopes" */
/** @import { ApiKeyFields } from "discourse/admin/models/api-key" */

const EXPIRY_PRESETS = {
  one_month: [1, "months"],
  three_months: [3, "months"],
  six_months: [6, "months"],
  one_year: [1, "years"],
};
const EXPIRY_OPTIONS = [...Object.keys(EXPIRY_PRESETS), "custom", "never"];

function expiryDescription(expiry) {
  const preset = EXPIRY_PRESETS[expiry];
  if (preset) {
    return i18n("admin.api.expiry.until", {
      date: moment()
        .add(...preset)
        .format("lll"),
    });
  }
}

export default class AdminConfigAreasApiKeysNew extends Component {
  @service dialog;
  @service router;
  @service siteSettings;
  @service store;

  @tracked loadingScopes = false;

  @tracked defaultAllowedIps = [];

  @tracked defaultAllowedIpsInvalid = false;

  /** @type {Record<string, ApiKeyScopeDefinition[]> | null} */
  @tracked scopes = null;

  /** @type {ApiKeyFields | null} */
  @tracked generatedApiKey = this.args.generatedApiKey ?? null;

  userModes = [
    { id: "all", name: i18n("admin.api.all_users") },
    { id: "single", name: i18n("admin.api.single_user") },
  ];

  expiryOptions = EXPIRY_OPTIONS.map((id) => ({
    id,
    name: i18n(`admin.api.expiry.${id}`),
  }));

  timeZone = Intl.DateTimeFormat().resolvedOptions().timeZone;

  /** @type {ApiKeyScopeDefinition[] | null} */
  globalScopes = null;

  constructor() {
    super(...arguments);
    if (!this.generatedApiKey) {
      this.#loadScopes();
    }
  }

  get listRoute() {
    return adminPageRoute("adminApiKeys.index", [], this.siteSettings);
  }

  get listRouteModels() {
    return [
      ...this.listRoute.models,
      { queryParams: { username: this.args.username } },
    ];
  }

  @cached
  get formData() {
    return {
      user_mode: this.args.username ? "single" : "all",
      user: this.args.user?.username,
      scope_mode: "global",
      scopes: buildScopesFormData(this.scopes),
      expiry: "six_months",
      expires_at: null,
      ...ipFormData(),
    };
  }

  @action
  validate(data, { addError, removeError }) {
    validateGranularScopes(data, { addError, removeError });

    if (data.expiry === "custom" && !(new Date(data.expires_at) > new Date())) {
      addError("expires_at", {
        title: i18n("admin.api.expiry.expires_at"),
        message: i18n("admin.api.expiry.future"),
      });
    } else {
      removeError("expires_at");
    }
  }

  @action
  updateUsername(field, selected) {
    field.set(selected[0]);
  }

  @action
  async save(data) {
    if (data.ipMode === "site" && !this.defaultAllowedIps.length) {
      const confirmed = await this.dialog.confirm({
        message: i18n("admin.api.ip.confirm_create_blocked"),
        confirmButtonLabel: "admin.api.ip.create_blocked",
      });
      if (!confirmed) {
        return;
      }
    }

    const payload = {
      description: data.description,
      scope_mode: data.scope_mode,
      expires_at: this.#expiresAt(data),
      allowed_ips: allowedIpsFor(data),
    };

    const scopes = scopesPayload(
      data.scope_mode,
      data.scopes,
      this.globalScopes
    );
    if (scopes) {
      payload.scopes = scopes;
    }

    if (data.user_mode === "single") {
      payload.username = data.user;
    }

    try {
      const result = await this.store.createRecord("api-key").save(payload);
      this.generatedApiKey = result.payload;
    } catch (error) {
      handleApiKeyError(error, this.router);
    }
  }

  #expiresAt({ expiry, expires_at }) {
    if (expiry === "custom") {
      return new Date(expires_at).toISOString();
    }
    const preset = EXPIRY_PRESETS[expiry];
    return preset
      ? moment()
          .add(...preset)
          .toISOString()
      : null;
  }

  async #loadScopes() {
    try {
      this.loadingScopes = true;
      const result = await loadApiKeyScopes();
      this.globalScopes = result.globalScopes;
      this.scopes = result.scopes;
      this.defaultAllowedIps = result.defaultAllowedIps;
      this.defaultAllowedIpsInvalid = result.defaultAllowedIpsInvalid;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loadingScopes = false;
    }
  }

  <template>
    <BackButton
      @label="admin.api_keys.back"
      @models={{this.listRoute.models}}
      @query={{hash username=@username}}
      @route={{this.listRoute.route}}
    />

    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <div class="admin-config-area-card">
          {{#if this.generatedApiKey}}
            <GeneratedApiKey @apiKey={{this.generatedApiKey}}>
              <DButton
                class="continue btn-default"
                @label="admin.api_keys.continue"
                @route={{this.listRoute.route}}
                @routeModels={{this.listRouteModels}}
              />
            </GeneratedApiKey>
          {{else}}
            <DConditionalLoadingSection @isLoading={{this.loadingScopes}}>
              <Form
                @data={{this.formData}}
                @onSubmit={{this.save}}
                @validate={{this.validate}}
                as |form transientData|
              >
                <form.Field
                  @format="large"
                  @name="description"
                  @title={{i18n "admin.api.description"}}
                  @type="input"
                  @validation="required"
                  as |field|
                >
                  <field.Control />
                </form.Field>

                <form.Field
                  @format="large"
                  @name="user_mode"
                  @title={{i18n "admin.api.user_mode"}}
                  @type="select"
                  @validation="required"
                  as |field|
                >
                  <field.Control
                    @options={{this.userModes}}
                    @variant="static"
                  />
                </form.Field>

                {{#if (eq transientData.user_mode "single")}}
                  <form.Field
                    @format="large"
                    @name="user"
                    @title={{i18n "admin.api.user"}}
                    @type="custom"
                    @validation="required"
                    as |field|
                  >
                    <field.Control>
                      {{! TODO (select-kit-replacement-cleanup) }}
                      {{#if this.siteSettings.enable_new_select_controls}}
                        <DSelectUser
                          @describedBy={{field.describedBy}}
                          @disabled={{field.disabled}}
                          @id={{field.id}}
                          @invalid={{if field.error true false}}
                          @onChange={{legacyPickOne
                            (fn this.updateUsername field)
                          }}
                          @texts={{hash
                            ariaLabel=field.title
                            placeholder=(i18n "admin.api.user_placeholder")
                            searchPlaceholder=(i18n
                              "admin.api.user_placeholder"
                            )
                          }}
                          @value={{field.value}}
                        />
                      {{else}}
                        {{! TODO (select-kit-replacement-cleanup) }}
                        <EmailGroupUserChooser
                          @onChange={{fn this.updateUsername field}}
                          @options={{hash
                            maximum=1
                            filterPlaceholder="admin.api.user_placeholder"
                          }}
                          @value={{field.value}}
                        />
                      {{/if}}
                    </field.Control>
                  </form.Field>
                {{/if}}

                <ApiKeyScopeFields
                  @form={{form}}
                  @transientData={{transientData}}
                />

                <form.Field
                  @format="large"
                  @helpText={{expiryDescription transientData.expiry}}
                  @name="expiry"
                  @title={{i18n "admin.api.expiry.title"}}
                  @type="select"
                  @validation="required"
                  as |field|
                >
                  <field.Control
                    @options={{this.expiryOptions}}
                    @variant="static"
                  />
                </form.Field>

                {{#if (eq transientData.expiry "custom")}}
                  <form.Field
                    @description={{i18n
                      "admin.api.expiry.timezone"
                      zone=this.timeZone
                    }}
                    @format="large"
                    @name="expires_at"
                    @title={{i18n "admin.api.expiry.expires_at"}}
                    @type="input"
                    @validation="required"
                    as |field|
                  >
                    <field.Control @type="datetime-local" />
                  </form.Field>
                {{else if (eq transientData.expiry "never")}}
                  <form.Alert @icon="triangle-exclamation" @type="warning">
                    {{i18n "admin.api.expiry.never_warning"}}
                  </form.Alert>
                {{/if}}

                <ApiKeyIpFields
                  @data={{transientData}}
                  @defaultInvalid={{this.defaultAllowedIpsInvalid}}
                  @defaults={{this.defaultAllowedIps}}
                  @form={{form}}
                />

                <form.Actions>
                  <form.Submit class="save" @label="admin.api_keys.save" />
                  <form.Button
                    class="btn-default"
                    @label="admin.api_keys.cancel"
                    @route={{this.listRoute.route}}
                    @routeModels={{this.listRouteModels}}
                  />
                </form.Actions>
              </Form>
            </DConditionalLoadingSection>
          {{/if}}
        </div>
      </div>
    </div>
  </template>
}
