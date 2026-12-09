import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ApiKeyScopeFields from "discourse/admin/components/api-key-scope-fields";
import GeneratedApiKey from "discourse/admin/components/generated-api-key";
import {
  buildScopesFormData,
  loadApiKeyScopes,
  scopesPayload,
  selectedScopes,
  validateGranularScopes,
} from "discourse/admin/lib/api-key-scopes";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { popupAjaxError } from "discourse/lib/ajax-error";
import EmailGroupUserChooser from "discourse/select-kit/components/email-group-user-chooser";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSection from "discourse/ui-kit/d-conditional-loading-section";
import { i18n } from "discourse-i18n";

/** @import { ApiKeyScopeDefinition, SelectedApiKeyScope } from "discourse/admin/lib/api-key-scopes" */
/**
 * @typedef {{
 *   description: string,
 *   scopeMode: "global" | "read_only" | "granular",
 *   scopes: SelectedApiKeyScope[] | null,
 *   expiresAt: string | null
 * }} CreatedApiKeyData
 */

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
  @service router;
  @service store;

  @tracked loadingScopes = false;

  /** @type {Record<string, ApiKeyScopeDefinition[]> | null} */
  @tracked scopes = null;

  /** @type {string | null} */
  @tracked generatedApiKey = this.args.generatedApiKey ?? null;

  /** @type {CreatedApiKeyData | null} */
  @tracked createdKeyData = null;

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

  get keyDetails() {
    const key = this.args.generatedApiKeyDetails;
    if (!key) {
      return this.createdKeyData;
    }
    return {
      description: key.description,
      scopeMode: key.scope_mode,
      expiresAt: key.expires_at,
      scopes:
        key.scope_mode === "granular"
          ? key.api_key_scopes.map((scope) => ({
              scope_id: `${scope.resource}:${scope.key}`,
              params: scope.parameters,
              ...scope.allowed_parameters,
            }))
          : null,
    };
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
    const payload = {
      description: data.description,
      scope_mode: data.scope_mode,
      expires_at: this.#expiresAt(data),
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
      this.generatedApiKey = result.payload.key;
      this.createdKeyData = {
        description: data.description,
        scopeMode: data.scope_mode,
        scopes:
          data.scope_mode === "granular" ? selectedScopes(data.scopes) : null,
        expiresAt: payload.expires_at,
      };
    } catch (error) {
      const nonce = error.jqXHR?.responseJSON?.second_factor_challenge_nonce;
      if (nonce) {
        this.router.transitionTo("second-factor-auth", {
          queryParams: { nonce },
        });
      } else {
        popupAjaxError(error);
      }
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
      const { globalScopes, scopes } = await loadApiKeyScopes();
      this.globalScopes = globalScopes;
      this.scopes = scopes;
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.loadingScopes = false;
    }
  }

  <template>
    <BackButton
      @label="admin.api_keys.back"
      @query={{hash username=@username}}
      @route="adminApiKeys.index"
    />

    <div class="admin-config-area">
      <div class="admin-config-area__primary-content">
        <div class="admin-config-area-card">
          {{#if this.generatedApiKey}}
            <GeneratedApiKey
              @apiKey={{this.generatedApiKey}}
              @details={{this.keyDetails}}
            >
              <DButton
                class="continue btn-default"
                @label="admin.api_keys.continue"
                @route="adminApiKeys.index"
                @routeModels={{hash queryParams=(hash username=@username)}}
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
                  <field.Control as |select|>
                    {{#each this.userModes as |userMode|}}
                      <select.Option
                        @value={{userMode.id}}
                      >{{userMode.name}}</select.Option>
                    {{/each}}
                  </field.Control>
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
                      <EmailGroupUserChooser
                        @onChange={{fn this.updateUsername field}}
                        @options={{hash
                          maximum=1
                          filterPlaceholder="admin.api.user_placeholder"
                        }}
                        @value={{field.value}}
                      />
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
                  <field.Control as |select|>
                    {{#each this.expiryOptions as |option|}}
                      <select.Option
                        @value={{option.id}}
                      >{{option.name}}</select.Option>
                    {{/each}}
                  </field.Control>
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

                <form.Actions>
                  <form.Submit class="save" @label="admin.api_keys.save" />
                  <form.Button
                    class="btn-default"
                    @label="admin.api_keys.cancel"
                    @route="adminApiKeys.index"
                    @routeModels={{hash queryParams=(hash username=@username)}}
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
