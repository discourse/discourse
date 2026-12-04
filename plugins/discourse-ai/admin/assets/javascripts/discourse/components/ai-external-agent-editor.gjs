import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { array, hash } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import BackButton from "discourse/components/back-button";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import {
  addUniqueValueToArray,
  removeValueFromArray,
} from "discourse/lib/array-tools";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { relativeAge } from "discourse/lib/formatter";
import ComboBox from "discourse/select-kit/components/combo-box";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import SelectKitRow from "discourse/select-kit/components/select-kit/select-kit-row";
import DPageSubheader from "discourse/ui-kit/d-page-subheader";
import dAvatar from "discourse/ui-kit/helpers/d-avatar";
import DSelect from "discourse/ui-kit/select/d-select";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";
import AiLlmSelector from "discourse/plugins/discourse-ai/discourse/components/ai-llm-selector";

const ROUTE = "adminPlugins.show.discourse-ai-agents";
const API = "/admin/plugins/discourse-ai/ai-agents";
const CHECK_ACCESS_ENDPOINT =
  "GET /discourse-ai/ai-bot/check-access.json?username=:username";

const t = (key, opts) => i18n(`discourse_ai.ai_agent.external.${key}`, opts);

class BotRow extends SelectKitRow {
  <template>
    {{#if this.item.avatar_template}}
      {{dAvatar this.item imageSize="tiny"}}
    {{/if}}
    <span class="name">{{this.label}}</span>
    {{#if this.item.keyStatus}}
      <span class="ai-external-agent-editor__candidate-status">
        {{this.item.keyStatus}}
      </span>
    {{/if}}
  </template>
}

class AiExternalBotPicker extends ComboBox {
  modifyComponentForRow() {
    return BotRow;
  }
}

export default class AiExternalAgentEditor extends Component {
  @service dialog;
  @service router;
  @service siteSettings;
  @service store;
  @service toasts;

  @tracked savedName;

  get agent() {
    return this.args.model.agent;
  }

  get bot() {
    return this.agent?.user;
  }

  @cached
  get formData() {
    const agent = this.agent;
    return {
      name: agent?.name || "",
      description: agent?.description || "",
      bot_source: "existing",
      user_id: agent?.user_id,
      allowed_group_ids: agent?.allowed_group_ids || [
        AUTO_GROUPS.trust_level_0.id,
      ],
      generate_titles: Boolean(agent?.title_llm_model_id),
      title_llm_model_id: agent?.title_llm_model_id,
      enabled: agent?.enabled ?? true,
    };
  }

  get botCandidates() {
    return this.args.model.bots?.map((bot) => ({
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
    return this.botCandidates?.map((bot) =>
      selectOption(bot, { disabled: bot.disabled })
    );
  }

  get keyStatus() {
    if (this.bot.last_used_at) {
      return t("api_key_last_used", {
        time: relativeAge(new Date(this.bot.last_used_at), {
          format: "medium-with-ago",
          wrapInSpan: false,
        }),
      });
    }
    return t(this.bot.has_api_key ? "api_key_unused" : "no_api_key");
  }

  @action
  async save({ bot_source, generate_titles, user_id, ...attributes }) {
    const isNew = !this.agent;
    const agents = this.args.model.agents.content;
    attributes.title_llm_model_id = generate_titles
      ? attributes.title_llm_model_id
      : null;
    if (isNew) {
      attributes.external_bot = true;
      if (bot_source === "new") {
        attributes.create_bot = true;
      } else {
        attributes.user_id = user_id;
      }
    }

    try {
      const { ai_agent: savedAgent } = await ajax(
        isNew ? `${API}.json` : `${API}/${this.agent.id}.json`,
        {
          type: isNew ? "POST" : "PUT",
          contentType: "application/json",
          data: JSON.stringify({ ai_agent: attributes }),
        }
      );

      const listAgent = agents.find((agent) => agent.id === savedAgent.id);
      if (listAgent) {
        listAgent.setProperties(savedAgent);
      } else {
        addUniqueValueToArray(
          agents,
          this.store.createRecord("ai-agent", savedAgent)
        );
      }

      if (isNew) {
        await this.router.replaceWith(`${ROUTE}.external-edit`, savedAgent.id);
      } else {
        this.savedName = savedAgent.name;
      }
      this.toasts.success({
        data: { message: i18n("discourse_ai.ai_agent.saved") },
        duration: "short",
      });
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  disconnect() {
    this.dialog.deleteConfirm({
      message: t("disconnect_confirm"),
      confirmButtonLabel: "discourse_ai.ai_agent.external.disconnect",
      didConfirm: async () => {
        try {
          await ajax(`${API}/${this.agent.id}.json`, { type: "DELETE" });
          const agents = this.args.model.agents.content;
          removeValueFromArray(
            agents,
            agents.find(({ id }) => id === this.agent.id)
          );
          this.router.transitionTo(ROUTE);
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  <template>
    <section class="admin-detail">
      <BackButton @label="discourse_ai.ai_agent.back" @route={{ROUTE}} />
      <div class="ai-external-agent-editor" ...attributes>
        <DPageSubheader
          @descriptionLabel={{unless this.agent (t "connect_description")}}
          @titleLabel={{or this.savedName this.agent.name (t "connect")}}
        />

        <Form @data={{this.formData}} @onSubmit={{this.save}} as |form data|>
          <form.Field
            @format="large"
            @name="name"
            @title={{i18n "discourse_ai.ai_agent.name"}}
            @type="input"
            @validation="required|length:1,100"
            as |field|
          >
            <field.Control />
          </form.Field>
          <form.Field
            @format="large"
            @name="description"
            @title={{i18n "discourse_ai.ai_agent.description"}}
            @tooltip={{t "description_help"}}
            @type="textarea"
            @validation="required|length:1,2000"
            as |field|
          >
            <field.Control />
          </form.Field>

          <form.Section @subtitle={{t "bot_description"}} @title={{t "bot"}}>
            {{#if this.agent}}
              {{#if this.bot.available}}
                <form.Container @format="large" @title={{t "bot_user"}}>
                  <div class="ai-external-agent-editor__account">
                    {{dAvatar this.bot imageSize="small"}}
                    <div>
                      <LinkTo
                        @models={{array this.bot.id this.bot.username}}
                        @route="adminUser"
                      >
                        <strong>{{this.bot.username}}</strong>
                      </LinkTo>
                      <div class="ai-external-agent-editor__key-status">
                        {{this.keyStatus}}
                      </div>
                    </div>
                  </div>
                </form.Container>
                <form.Alert>
                  <ol class="ai-external-agent-editor__protocol">
                    <li>{{t "listen"}}
                      <code>/message-bus/:client_id/poll</code>
                      →
                      <code>/notification-alert/{{this.bot.id}}</code></li>
                    <li>{{t "read"}} <code>GET /t/:topic_id.json</code></li>
                    <li>{{t "check_access"}}
                      <code>{{CHECK_ACCESS_ENDPOINT}}</code></li>
                    <li>{{t "typing"}}
                      <code>POST /presence/update</code>
                      →
                      <code>/discourse-presence/reply/:topic_id</code></li>
                    <li>{{t "reply"}} <code>POST /posts.json</code></li>
                  </ol>
                </form.Alert>
              {{else}}
                <form.Alert>{{t "bot_unavailable"}}</form.Alert>
              {{/if}}
            {{else}}
              <form.Field
                @format="large"
                @name="bot_source"
                @showTitle={{false}}
                @title={{t "bot_user"}}
                @type="radio-group"
                as |field|
              >
                <field.Control as |group|>
                  <group.Radio @value="existing">{{t
                      "existing_bot"
                    }}</group.Radio>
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
                        class="ai-external-agent-editor__picker"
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
                          <span
                            class="ai-external-agent-editor__candidate-status"
                          >
                            {{option.record.keyStatus}}
                          </span>
                        </:option>
                      </DSelect>
                    {{else}}
                      <AiExternalBotPicker
                        class="ai-external-agent-editor__picker"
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
                <div class="ai-external-agent-editor__hint">
                  {{t "picker_hint"}}
                  <LinkTo @model="bots" @route="adminUsersList.show">{{t
                      "manage_bots"
                    }}</LinkTo>
                </div>
              {{/if}}
            {{/if}}
          </form.Section>

          <form.Section
            @subtitle={{t "access_description"}}
            @title={{t "access"}}
          >
            <form.Field
              @format="large"
              @name="allowed_group_ids"
              @title={{i18n "discourse_ai.ai_agent.allowed_groups"}}
              @type="custom"
              as |field|
            >
              <field.Control>
                {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
                {{#if this.siteSettings.enable_new_select_controls}}
                  <DSelectGroup
                    @ariaLabelledBy={{field.labelId}}
                    @describedBy={{field.describedBy}}
                    @id={{field.id}}
                    @invalid={{if field.error true false}}
                    @multiple={{true}}
                    @onChange={{field.set}}
                    @options={{@model.groups}}
                    @value={{field.value}}
                  />
                {{else}}
                  <GroupChooser
                    @content={{@model.groups}}
                    @onChange={{field.set}}
                    @value={{field.value}}
                  />
                {{/if}}
              </field.Control>
            </form.Field>
          </form.Section>

          <form.Section @title={{t "titles"}}>
            <form.Field
              @format="large"
              @name="generate_titles"
              @showTitle={{false}}
              @title={{t "generate_titles"}}
              @type="checkbox"
              as |field|
            >
              <field.Control />
            </form.Field>
            {{#if data.generate_titles}}
              <form.Field
                @format="large"
                @name="title_llm_model_id"
                @title={{t "title_model"}}
                @type="custom"
                @validation="required"
                as |field|
              >
                <field.Control>
                  <AiLlmSelector
                    @field={{field}}
                    @llms={{@model.agents.resultSetMeta.llms}}
                    @onChange={{field.set}}
                    @value={{field.value}}
                  />
                </field.Control>
              </form.Field>
            {{/if}}
          </form.Section>

          {{#if this.agent}}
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
          {{/if}}

          <form.Actions>
            {{#if this.agent}}
              <form.Submit @label="discourse_ai.ai_agent.save" />
              <form.Button
                class="btn-danger"
                @action={{this.disconnect}}
                @icon="link-slash"
                @label="discourse_ai.ai_agent.external.disconnect"
              />
            {{else}}
              <form.Submit @label="discourse_ai.ai_agent.external.connect" />
            {{/if}}
          </form.Actions>
        </Form>
      </div>
    </section>
  </template>
}
