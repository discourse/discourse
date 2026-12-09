import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import GeneratedApiKey from "discourse/admin/components/generated-api-key";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { removeValueFromArray } from "discourse/lib/array-tools";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";
import {
  AGENTS_API,
  AGENTS_ROUTE,
  externalAgentText as t,
  saveExternalAgent,
  updateBotFeatureOnList,
} from "../lib/external-ai-agent.js";
import {
  ExternalAgentIdentity,
  ExternalAgentOptions,
} from "./ai-external-agent-fields.gjs";
import AiExternalAgentInstructions from "./ai-external-agent-instructions.gjs";
import AiExternalAgentSetup from "./ai-external-agent-setup.gjs";
import AiExternalAgentDisconnect from "./modal/ai-external-agent-disconnect.gjs";

export default class AiExternalAgentEditor extends Component {
  @service externalAiAgentKey;
  @service modal;
  @service router;
  @service toasts;

  @tracked updatedAgent;
  @tracked updatedFeature;
  @tracked apiKey;
  @tracked generatingKey = false;

  constructor() {
    super(...arguments);
    this.apiKey =
      this.args.model.generatedApiKey ??
      this.externalAiAgentKey.take(this.agent.id);
  }

  get agent() {
    return this.updatedAgent ?? this.args.model.agent;
  }

  get feature() {
    return this.updatedFeature ?? this.args.model.feature;
  }

  @cached
  get formData() {
    const {
      name,
      description,
      allowed_group_ids,
      title_llm_model_id,
      enabled,
    } = this.args.model.agent;
    return {
      name,
      description,
      allowed_group_ids,
      title_llm_model_id,
      generate_titles: Boolean(title_llm_model_id),
      enabled,
    };
  }

  get #listAgent() {
    return this.args.model.agents.content.find(
      ({ id }) => id === this.agent.id
    );
  }

  @action
  async refreshFeature() {
    const { ai_agent, ai_bot_feature } = await ajax(
      `${AGENTS_API}/${this.agent.id}/external.json`
    );
    this.updatedFeature = ai_bot_feature;
    this.#updateAgent(ai_agent);
    updateBotFeatureOnList(this.args.model.agents, ai_bot_feature.enabled);
  }

  @action
  async generateKey() {
    this.generatingKey = true;
    try {
      const { ai_agent, generated_api_key } = await ajax(
        `${AGENTS_API}/${this.agent.id}/api-key.json`,
        { type: "POST" }
      );
      this.#updateAgent(ai_agent);
      this.apiKey = generated_api_key;
    } catch (error) {
      const nonce = error.jqXHR?.responseJSON?.second_factor_challenge_nonce;
      if (nonce) {
        this.router.transitionTo("second-factor-auth", {
          queryParams: { nonce },
        });
      } else {
        popupAjaxError(error);
      }
    } finally {
      this.generatingKey = false;
    }
  }

  @action
  async save({ generate_titles, ...attributes }) {
    attributes.title_llm_model_id = generate_titles
      ? attributes.title_llm_model_id
      : null;
    try {
      const { ai_agent } = await saveExternalAgent(attributes, this.agent.id);
      this.#updateAgent(ai_agent);
      this.toasts.success({
        data: { message: i18n("discourse_ai.ai_agent.saved") },
        duration: "short",
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  showDisconnect() {
    this.modal.show(AiExternalAgentDisconnect, {
      model: {
        count: this.agent.setup.generated_keys,
        botRoles: this.agent.setup.bot_roles,
        pendingAdminConfirmation: this.agent.setup.pending_admin_confirmation,
        unfinishedAdminVerification:
          this.agent.setup.unfinished_admin_verification,
        username: this.agent.user?.username,
        onDisconnect: this.disconnect,
      },
    });
  }

  @action
  async disconnect(revokeKeys, revokeRoles, cancelPendingAdmin) {
    const url = `${AGENTS_API}/${this.agent.id}.json`;
    const query = new URLSearchParams();
    if (revokeKeys) {
      query.set("revoke_api_keys", true);
    }
    if (revokeRoles) {
      query.set("revoke_roles", true);
    }
    if (cancelPendingAdmin === false) {
      query.set("cancel_pending_admin", false);
    }
    await ajax(query.size ? `${url}?${query}` : url, { type: "DELETE" });
    removeValueFromArray(this.args.model.agents.content, this.#listAgent);
    this.router.transitionTo(AGENTS_ROUTE);
  }

  #updateAgent(agent) {
    const listAgent = this.#listAgent;
    this.updatedAgent = agent;
    listAgent?.setProperties(agent);
  }

  <template>
    <DBreadcrumbsItem
      @label={{i18n "discourse_ai.ai_agent.short_title"}}
      @path={{AGENTS_API}}
    />
    <section class="admin-detail ai-external-agent-editor" ...attributes>
      <BackButton @label="discourse_ai.ai_agent.back" @route={{AGENTS_ROUTE}} />
      <DPageSubheader @titleLabel={{this.agent.name}} />
      <div class="ai-external-agent-editor__cards">
        {{#if this.apiKey}}
          <AdminConfigAreaCard
            class="ai-external-agent-editor__api-key"
            @heading="discourse_ai.ai_agent.external.api_key"
            {{dScrollIntoView this.apiKey (hash block="start")}}
          >
            <:content>
              <GeneratedApiKey @apiKey={{this.apiKey}} />
            </:content>
          </AdminConfigAreaCard>
        {{/if}}
        <AiExternalAgentSetup
          @agent={{this.agent}}
          @feature={{this.feature}}
          @generatingKey={{this.generatingKey}}
          @groups={{@model.groups}}
          @onEnable={{this.refreshFeature}}
          @oneTimeKeyVisible={{this.apiKey}}
          @onGenerateKey={{this.generateKey}}
          @onUpdateRoles={{this.refreshFeature}}
          @showRefreshNote={{this.updatedFeature}}
        />
        <AiExternalAgentInstructions @agent={{this.agent}} />
        <AdminConfigAreaCard
          class="ai-external-agent-settings"
          @heading="discourse_ai.ai_agent.external.settings"
        >
          <:content>
            <Form
              @data={{this.formData}}
              @onSubmit={{this.save}}
              as |form data|
            >
              <ExternalAgentIdentity @form={{form}} />
              <ExternalAgentOptions
                @form={{form}}
                @generateTitles={{data.generate_titles}}
                @groups={{@model.groups}}
                @llms={{@model.agents.resultSetMeta.llms}}
              />
              <form.Section @title={{t "status"}}>
                <form.Field
                  @format="large"
                  @name="enabled"
                  @title={{i18n "discourse_ai.ai_agent.enabled"}}
                  @type="toggle"
                  as |field|
                >
                  <field.Control />
                </form.Field>
              </form.Section>
              <form.Actions>
                <form.Submit @label="discourse_ai.ai_agent.save" />
                <form.Button
                  class="btn-danger"
                  @action={{this.showDisconnect}}
                  @icon="link-slash"
                  @label="discourse_ai.ai_agent.external.disconnect"
                />
              </form.Actions>
            </Form>
          </:content>
        </AdminConfigAreaCard>
      </div>
    </section>
  </template>
}
