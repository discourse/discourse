import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import { createBotUsernameSuggester } from "discourse/admin/lib/bot-username-suggester";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { extractError, popupAjaxError } from "discourse/lib/ajax-error";
import { addUniqueValueToArray } from "discourse/lib/array-tools";
import { AUTO_GROUPS } from "discourse/lib/constants";
import ComboBox from "discourse/select-kit/components/combo-box";
import SelectKitRow from "discourse/select-kit/components/select-kit/select-kit-row";
import DBreadcrumbsItem from "discourse/ui-kit/d-breadcrumbs-item";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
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
import AiExternalAgentNotice from "./ai-external-agent-notice.gjs";

class BotRow extends SelectKitRow {
  <template>
    {{#if this.item.avatar_template}}
      {{dAvatar this.item imageSize="tiny"}}
    {{/if}}
    <span class="name">{{this.label}}</span>
    <span
      class="ai-external-agent-connect__candidate-status"
    >{{this.item.keyStatus}}</span>
  </template>
}

class AiExternalBotPicker extends ComboBox {
  modifyComponentForRow() {
    return BotRow;
  }
}

export default class AiExternalAgentConnect extends Component {
  @service externalAiAgentKey;
  @service router;
  @service site;
  @service siteSettings;
  @service store;
  @service toasts;

  @tracked featureEnabled = false;

  #formApi;
  #suggestUsername = createBotUsernameSuggester(
    this,
    () => this.#formApi,
    "bot_username"
  );

  @cached
  get formData() {
    return {
      name: "",
      description: "",
      bot_source: this.hasSelectableBots ? "existing" : "new",
      bot_username: "",
      bot_trust_level: 2,
      generate_api_key: true,
      allowed_group_ids: [AUTO_GROUPS.trust_level_0.id],
      generate_titles: false,
    };
  }

  get botCandidates() {
    return this.args.model.bots.map((bot) => ({
      ...bot,
      name: bot.username,
      disabled: Boolean(bot.agent_name),
      keyStatus: bot.agent_name
        ? t("used_by", { name: bot.agent_name })
        : t(bot.has_api_key ? "has_api_key" : "no_api_key"),
    }));
  }

  /** The bots, with those that already belong to an agent disabled. */
  get botOptions() {
    return this.botCandidates.map((bot) =>
      selectOption(bot, { disabled: bot.disabled })
    );
  }

  get hasSelectableBots() {
    return this.botCandidates.some((bot) => !bot.disabled);
  }

  get feature() {
    return this.featureEnabled
      ? { ...this.args.model.feature, enabled: true }
      : this.args.model.feature;
  }

  get trustLevels() {
    return this.site.trustLevels.filter(({ id }) => id > 0 && id <= 4);
  }

  get usernameValidation() {
    return `required|length:${this.siteSettings.min_username_length},${this.siteSettings.max_username_length}`;
  }

  @action
  registerFormApi(api) {
    this.#formApi = api;
  }

  @action
  async updateName(name, { set }) {
    await set("name", name);
    this.#suggestUsername(name);
  }

  @action
  markFeatureEnabled() {
    this.featureEnabled = true;
    updateBotFeatureOnList(this.args.model.agents, true);
  }

  @action
  async connect({
    bot_source,
    bot_username,
    bot_trust_level,
    user_id,
    generate_titles,
    ...attributes
  }) {
    this.#formApi.removeError("base");
    const bot =
      bot_source === "new"
        ? {
            create_bot: true,
            bot_username,
            bot_trust_level: Number(bot_trust_level),
          }
        : { user_id };

    let result;
    try {
      result = await saveExternalAgent({
        ...attributes,
        ...bot,
        external_bot: true,
        title_llm_model_id: generate_titles
          ? attributes.title_llm_model_id
          : null,
      });
    } catch (error) {
      this.#formApi.addError("base", {
        title: t("connect"),
        message: extractError(error),
      });
      return;
    }

    const { ai_agent: agent, generated_api_key: key } = result;
    addUniqueValueToArray(
      this.args.model.agents.content,
      this.store.createRecord("ai-agent", agent)
    );
    this.externalAiAgentKey.handOff(agent.id, key);
    try {
      await this.router.replaceWith(`${AGENTS_ROUTE}.external-edit`, agent.id);
    } catch (error) {
      this.externalAiAgentKey.take(agent.id);
      if (error.name !== "TransitionAborted") {
        popupAjaxError(error);
      }
      return;
    }
    this.toasts.success({
      data: { message: t("connected_toast") },
      duration: "short",
    });
  }

  <template>
    <DBreadcrumbsItem
      @label={{i18n "discourse_ai.ai_agent.short_title"}}
      @path={{AGENTS_API}}
    />
    <section class="admin-detail ai-external-agent-connect" ...attributes>
      <BackButton @label="discourse_ai.ai_agent.back" @route={{AGENTS_ROUTE}} />
      <DPageSubheader
        @descriptionLabel={{t "connect_description"}}
        @titleLabel={{t "connect"}}
      />
      {{#if this.feature.enabled}}
        {{#if (and this.featureEnabled this.feature.sidebar_link)}}
          <p class="alert alert-info">{{t "notice.refresh"}}</p>
        {{/if}}
      {{else}}
        <AiExternalAgentNotice
          @connecting={{true}}
          @feature={{this.feature}}
          @onEnable={{this.markFeatureEnabled}}
        />
      {{/if}}

      <Form
        @data={{this.formData}}
        @onRegisterApi={{this.registerFormApi}}
        @onSubmit={{this.connect}}
        as |form data|
      >
        <ExternalAgentIdentity
          @form={{form}}
          @onNameChange={{this.updateName}}
        />
        <form.Section @subtitle={{t "bot_description"}} @title={{t "bot"}}>
          <form.Field
            @format="large"
            @name="bot_source"
            @showTitle={{false}}
            @title={{t "bot_user"}}
            @type="radio-group"
            as |field|
          >
            <field.Control as |group|>
              <group.Radio @value="existing">{{t "existing_bot"}}</group.Radio>
              <group.Radio @value="new">{{t "new_bot"}}</group.Radio>
            </field.Control>
          </form.Field>
          {{#if (eq data.bot_source "existing")}}
            <form.Field
              @format="large"
              @name="user_id"
              @title={{t "bot_user"}}
              @type="custom"
              @validation="required"
              as |field|
            >
              <field.Control>
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                {{#if this.siteSettings.enable_new_select_controls}}
                  <DSelect
                    class="ai-external-agent-connect__picker"
                    @ariaLabelledBy={{field.labelId}}
                    @ariaRequired={{field.required}}
                    @clearMode="never"
                    @describedBy={{field.describedBy}}
                    @id={{field.id}}
                    @invalid={{if field.error true false}}
                    @labelField="username"
                    @onChange={{field.set}}
                    @options={{this.botOptions}}
                    @texts={{hash placeholder=(t "choose_bot")}}
                    @value={{field.value}}
                  >
                    <:option as |option|>
                      {{#if option.record.avatar_template}}
                        {{dAvatar option.record imageSize="tiny"}}
                      {{/if}}
                      <span class="name">{{option.label}}</span>
                      <span class="ai-external-agent-connect__candidate-status">
                        {{option.record.keyStatus}}
                      </span>
                    </:option>
                  </DSelect>
                {{else}}
                  <AiExternalBotPicker
                    class="ai-external-agent-connect__picker"
                    @content={{this.botCandidates}}
                    @onChange={{field.set}}
                    @options={{hash
                      filterable=true
                      none="discourse_ai.ai_agent.external.choose_bot"
                    }}
                    @value={{field.value}}
                  />
                {{/if}}
              </field.Control>
            </form.Field>
            <p class="ai-external-agent-connect__hint">
              <DInterpolatedTranslation
                @key={{if
                  this.hasSelectableBots
                  "discourse_ai.ai_agent.external.picker_hint"
                  "discourse_ai.ai_agent.external.no_candidates"
                }}
                as |Placeholder|
              >
                <Placeholder @name="link"><LinkTo
                    @model="bots"
                    @route="adminUsersList.show"
                  >{{t "manage_bots"}}</LinkTo></Placeholder>
              </DInterpolatedTranslation>
            </p>
          {{else}}
            <form.Field
              @format="large"
              @name="bot_username"
              @title={{i18n "admin.users.bots.username"}}
              @type="input"
              @validation={{this.usernameValidation}}
              as |field|
            >
              <field.Control />
            </form.Field>
            <form.Field
              @description={{t "trust_level_description"}}
              @format="large"
              @name="bot_trust_level"
              @title={{i18n "admin.users.bots.trust_level"}}
              @type="select"
              @validation="required"
              as |field|
            >
              <field.Control
                @labelField="detailedName"
                @options={{this.trustLevels}}
                @variant="static"
              />
            </form.Field>
          {{/if}}
          <form.Field
            @description={{t "generate_key_description"}}
            @format="large"
            @name="generate_api_key"
            @title={{t "generate_api_key"}}
            @type="checkbox"
            as |field|
          >
            <field.Control />
          </form.Field>
        </form.Section>
        <ExternalAgentOptions
          @form={{form}}
          @generateTitles={{data.generate_titles}}
          @groups={{@model.groups}}
          @llms={{@model.agents.resultSetMeta.llms}}
        />
        <form.Actions>
          <form.Submit @label="discourse_ai.ai_agent.external.connect" />
        </form.Actions>
      </Form>
    </section>
  </template>
}
