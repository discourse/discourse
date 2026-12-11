import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import DButton from "discourse/ui-kit/d-button";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";
import AiSecretSelector from "./ai-secret-selector.gjs";

function aliasError(alias, contracts, index) {
  if (!alias || !/^[a-zA-Z0-9_]{1,100}$/.test(alias)) {
    return "discourse_ai.tools.invalid_credential_alias";
  }
  if (contracts.some((entry, i) => i !== index && entry.alias === alias)) {
    return "discourse_ai.tools.duplicate_credential_alias";
  }
}

export default class AiToolCredentials extends Component {
  @tracked aliasError;

  #focusTarget;

  @action
  credentialName(id) {
    return this.args.secrets?.find((credential) => credential.id === id)?.name;
  }

  @action
  edit(index) {
    this.aliasError = null;
    this.args.onEdit(index);
  }

  @action
  add() {
    const index = this.args.contracts.length;
    this.args.form.addItemToCollection("secret_contracts", {
      alias: "",
      ai_secret_id: null,
    });
    this.edit(index);
  }

  @action
  finish(contract, index) {
    this.aliasError = aliasError(contract.alias, this.args.contracts, index);
    if (this.aliasError) {
      return;
    }
    this.#focusTarget = index;
    this.edit(null);
  }

  @action
  restoreFocus(target, element) {
    if (this.#focusTarget === target) {
      this.#focusTarget = null;
      element.focus({ preventScroll: true });
    }
  }

  @action
  validateAlias(index, name, value, { data, addError }) {
    this.aliasError = null;
    const error = aliasError(value, data.secret_contracts, index);
    if (value && error) {
      addError(name, {
        title: i18n("discourse_ai.tools.secret_alias"),
        message: i18n(error),
      });
    }
  }

  @action
  remove(removeItem, index) {
    this.#focusTarget = "add";
    removeItem(index);
    this.edit(null);
  }

  <template>
    <section class="ai-tool-editor__box ai-tool-editor__resources">
      <div class="ai-tool-editor__box-heading">
        <h3>{{i18n "discourse_ai.secrets.short_title"}}</h3>
        {{#if (eq @editingIndex null)}}
          <DButton
            class="btn-default"
            @action={{this.add}}
            @icon="plus"
            @label="discourse_ai.tools.add_secret_contract"
            {{didInsert (fn this.restoreFocus "add")}}
          />
        {{/if}}
      </div>
      {{#unless @contracts.length}}
        <p>{{i18n "discourse_ai.tools.credentials_help"}}</p>
      {{/unless}}
      <@form.Collection @name="secret_contracts" as |collection index contract|>
        <div class="ai-tool-editor__credential">
          {{#if (eq @editingIndex index)}}
            <div class="ai-tool-editor__credential-fields">
              <collection.Field
                @format="full"
                @helpText={{i18n "discourse_ai.tools.secret_alias_help"}}
                @name="alias"
                @title={{i18n "discourse_ai.tools.secret_alias"}}
                @type="input"
                @validate={{fn this.validateAlias index}}
                @validation="required"
                as |field|
              >
                <field.Control {{dAutoFocus}} />
              </collection.Field>
              <collection.Field
                @format="full"
                @name="ai_secret_id"
                @title={{i18n "discourse_ai.tools.secret_credential"}}
                @type="custom"
                as |field|
              >
                <field.Control>
                  <AiSecretSelector
                    @createLabel="discourse_ai.secrets.create_new"
                    @onChange={{field.set}}
                    @placeholder="discourse_ai.tools.select_credential"
                    @secrets={{@secrets}}
                    @value={{field.value}}
                  />
                </field.Control>
              </collection.Field>
            </div>
            {{#if this.aliasError}}
              <p role="alert">{{i18n this.aliasError}}</p>
            {{/if}}
            <div class="ai-tool-editor__resource-actions">
              <DButton
                class="btn-flat"
                @action={{fn this.remove collection.remove index}}
                @label="discourse_ai.tools.remove_secret_contract"
              />
              <DButton
                class="btn-default"
                @action={{fn this.finish contract index}}
                @label="discourse_ai.tools.done"
              />
            </div>
          {{else}}
            <div class="ai-tool-editor__credential-summary">
              <code>{{contract.alias}}</code>
              {{#if contract.ai_secret_id}}
                <span>{{this.credentialName contract.ai_secret_id}}</span>
              {{/if}}
              <DButton
                class="btn-flat"
                @action={{fn this.edit index}}
                @disabled={{not (eq @editingIndex null)}}
                @label={{if
                  contract.ai_secret_id
                  "discourse_ai.tools.edit"
                  "discourse_ai.tools.choose_credential"
                }}
                {{didInsert (fn this.restoreFocus index)}}
              />
            </div>
          {{/if}}
        </div>
      </@form.Collection>
    </section>
  </template>
}
