import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash, uniqueId } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { bind } from "discourse/lib/decorators";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import CredentialModal from "../credential/modal.gjs";
import ExpressionWrapper from "./expression-wrapper.gjs";
import OptionsSelect from "./options-select.gjs";

export default class Credential extends Component {
  @service modal;
  @service siteSettings;

  @tracked credentials = null;

  labelId = uniqueId();

  #credentialsRequest;

  constructor() {
    super(...arguments);
    this.#credentialsRequest = this.#loadCredentials();
  }

  get credentialTypes() {
    return [
      this.args.credentialTypes ||
        this.args.schema?.credential_types ||
        this.args.schema?.credential_type,
    ]
      .flat()
      .filter(Boolean);
  }

  get value() {
    return this.args.value?.id || this.args.field?.value || null;
  }

  get options() {
    return (this.credentials || [])
      .filter(
        (c) =>
          this.credentialTypes.length === 0 ||
          this.credentialTypes.includes(c.credential_type)
      )
      .map((c) => ({
        id: c.id?.toString(),
        name: c.name,
        credential_type: c.credential_type,
      }));
  }

  /** Waits for the credentials to name the held one. */
  @bind
  async resolveCredential([id]) {
    await this.#credentialsRequest;
    return this.options.filter((option) => option.id === String(id));
  }

  @action
  handleChange(value) {
    if (this.args.onChange) {
      const selected = this.options.find(
        (c) => c.id.toString() === value?.toString()
      );
      this.args.onChange(
        value
          ? {
              id: value.toString(),
              credential_type:
                selected?.credential_type || this.credentialTypes[0] || null,
            }
          : null
      );
    } else {
      this.args.field.set(value ? parseInt(value, 10) : null);
    }
  }

  @action
  setupCredential() {
    this.modal.show(CredentialModal, {
      model: {
        credential: null,
        onSave: async (data) => {
          const result = await ajax(
            "/admin/plugins/discourse-workflows/credentials.json",
            { type: "POST", data }
          );
          await this.#loadCredentials();
          this.handleChange(result.credential.id);
        },
      },
    });
  }

  async #loadCredentials() {
    try {
      const credentialType =
        this.credentialTypes.length === 1 ? this.credentialTypes[0] : null;
      const url = credentialType
        ? `/admin/plugins/discourse-workflows/credentials.json?type=${credentialType}`
        : "/admin/plugins/discourse-workflows/credentials.json";
      const result = await ajax(url);
      this.credentials = result.credentials;
    } catch (e) {
      popupAjaxError(e);
    }
  }

  <template>
    <ExpressionWrapper
      @dynamicValueHint={{@dynamicValueHint}}
      @field={{if @field @field (hash value=this.value)}}
      @placeholder={{@placeholder}}
      @schema={{@schema}}
      @session={{@session}}
      @supportsExpression={{@supportsExpression}}
    >
      {{#if @label}}
        <label class="workflows-property-engine__label" id={{this.labelId}}>
          {{~@label~}}
        </label>
      {{/if}}
      <div class="workflows-property-engine__select-with-action">
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <OptionsSelect
            @field={{@field}}
            @labelledBy={{if @label this.labelId}}
            @none="discourse_workflows.credentials.select_credential"
            @onChange={{this.handleChange}}
            @options={{this.options}}
            @resolveValues={{this.resolveCredential}}
            @value={{this.value}}
          />
        {{else}}
          <ComboBox
            @content={{this.options}}
            @nameProperty="name"
            @onChange={{this.handleChange}}
            @options={{hash none="discourse_workflows.credentials.select_type"}}
            @value={{this.value}}
            @valueProperty="id"
          />
        {{/if}}
        {{#unless this.value}}
          <DButton
            class="btn-default"
            @action={{this.setupCredential}}
            @icon="plus"
            @label="discourse_workflows.credentials.set_up_credential"
          />
        {{/unless}}
      </div>
    </ExpressionWrapper>
  </template>
}
