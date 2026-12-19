import Component from "@glimmer/component";
import { get } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import BotRoleActions from "discourse/admin/components/bot-role-actions";
import BotRoleDetails from "discourse/admin/components/bot-role-details";
import BotRoleKeyAuditLink from "discourse/admin/components/bot-role-key-audit-link";
import GeneratedApiKey from "discourse/admin/components/generated-api-key";
import adminPageRouteName from "discourse/admin/helpers/admin-page-route-name";
import {
  BOT_ROLES,
  botRoleText,
  formatBotRoleDate,
} from "discourse/admin/lib/bot-roles";
import formatUsername from "discourse/helpers/format-username";
import { relativeAge } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dScrollIntoView from "discourse/ui-kit/modifiers/d-scroll-into-view";
import { i18n } from "discourse-i18n";
import {
  externalAgentText as t,
  formatExternalAgentGroups,
} from "../lib/external-ai-agent.js";
import AiExternalAgentInstructions from "./ai-external-agent-instructions.gjs";
import AiExternalAgentNotice from "./ai-external-agent-notice.gjs";
import SetupRow from "./ai-external-agent-setup-row.gjs";

function timeAgo(timestamp) {
  return relativeAge(new Date(timestamp), {
    format: "medium-with-ago",
    wrapInSpan: false,
  });
}

function roleTitle(role, state) {
  if (state.state === "absent" && state.pending) {
    return t("setup.roles.pending");
  }
  if (state.expires_at) {
    return t(`setup.roles.${state.overdue ? "expired" : "until"}.${role}`, {
      date: formatBotRoleDate(state.expires_at),
    });
  }
  return t(`setup.roles.title.${role}`);
}

export default class AiExternalAgentSetup extends Component {
  get setup() {
    return this.args.agent.setup;
  }

  get visibleRoles() {
    const roles = this.setup.bot_roles;
    return roles
      ? BOT_ROLES.filter(
          (role) => roles[role].state !== "absent" || roles[role].pending
        )
      : [];
  }

  get grantableRoles() {
    return BOT_ROLES.filter(
      (role) =>
        this.setup.bot_roles?.[role].can_grant &&
        !this.visibleRoles.includes(role)
    );
  }

  get agentGroupNames() {
    return formatExternalAgentGroups(
      this.args.groups.filter(({ id }) =>
        this.args.agent.allowed_group_ids.includes(id)
      )
    );
  }

  get siteGroupNames() {
    return formatExternalAgentGroups(this.setup.site_groups);
  }

  get talkUrl() {
    if (this.setup.can_talk) {
      const agent = encodeURIComponent(this.args.agent.name);
      return getURL(`/discourse-ai/ai-bot/conversations?agent=${agent}`);
    }
  }

  <template>
    <AdminConfigAreaCard
      class="ai-external-agent-setup"
      ...attributes
      @heading="discourse_ai.ai_agent.external.setup.title"
    >
      <:content>
        <ul class="ai-external-agent-setup__list">
          {{#if this.setup.feature_enabled}}
            <SetupRow
              @icon="circle-check"
              @state="--done"
              @title={{t "setup.feature_on"}}
            >
              <:detail>{{t "setup.feature_on_detail"}}</:detail>
            </SetupRow>
          {{else}}
            <li class="ai-external-agent-setup__item">
              <span class="ai-external-agent-setup__icon --todo">{{dIcon
                  "circle-exclamation"
                }}</span>
              <AiExternalAgentNotice
                @feature={{@feature}}
                @onEnable={{@onEnable}}
              />
            </li>
          {{/if}}

          <SetupRow
            @icon={{if
              this.setup.bot_available
              "circle-check"
              "circle-exclamation"
            }}
            @state={{if this.setup.bot_available "--done" "--todo"}}
            @title={{t "setup.account"}}
          >
            <:detail>
              {{#if @agent.user}}
                <LinkTo
                  @models={{array @agent.user.id @agent.user.username}}
                  @route={{adminPageRouteName "adminUser"}}
                >@{{formatUsername @agent.user.username}}</LinkTo>
              {{/if}}
              {{#if this.setup.bot_available}}
                {{t "setup.account_detail" level=this.setup.trust_level}}
              {{else}}
                {{t "bot_unavailable"}}
              {{/if}}
            </:detail>
          </SetupRow>

          {{#if this.setup.bot_roles}}
            {{#if this.visibleRoles.length}}
              {{#each this.visibleRoles as |role|}}
                {{#let (get this.setup.bot_roles role) as |state|}}
                  <SetupRow
                    class="ai-external-agent-setup__role"
                    @icon="shield-halved"
                    @state="--idle"
                    @title={{roleTitle role state}}
                  >
                    <:detail>
                      <BotRoleDetails @state={{state}} />
                      {{#if
                        (and
                          (eq role "admin")
                          (eq state.state "managed")
                          (not state.overdue)
                          this.setup.api_keys.global
                        )
                      }}
                        {{t "setup.roles.global_key"}}
                      {{/if}}
                    </:detail>
                    <:actions>
                      <BotRoleActions
                        @activeKeys={{this.setup.api_keys.active}}
                        @bot={{@agent.user}}
                        @oneTimeKeyVisible={{@generatedApiKey}}
                        @onUpdate={{@onUpdateRoles}}
                        @returnId={{@agent.id}}
                        @returnTo="ai_external_agent"
                        @role={{role}}
                        @state={{state}}
                      />
                      {{#if (eq role (get this.visibleRoles 0))}}
                        {{#each this.grantableRoles as |availableRole|}}
                          <BotRoleActions
                            @activeKeys={{this.setup.api_keys.active}}
                            @bot={{@agent.user}}
                            @oneTimeKeyVisible={{@generatedApiKey}}
                            @onUpdate={{@onUpdateRoles}}
                            @returnId={{@agent.id}}
                            @returnTo="ai_external_agent"
                            @role={{availableRole}}
                            @state={{get this.setup.bot_roles availableRole}}
                          />
                        {{/each}}
                      {{/if}}
                    </:actions>
                  </SetupRow>
                {{/let}}
              {{/each}}
            {{else}}
              <SetupRow
                class="ai-external-agent-setup__role"
                @icon="circle-info"
                @state="--idle"
                @title={{t "setup.roles.none"}}
              >
                <:detail>{{t "setup.roles.none_detail"}}</:detail>
                <:actions>
                  {{#each this.grantableRoles as |role|}}
                    <BotRoleActions
                      @activeKeys={{this.setup.api_keys.active}}
                      @bot={{@agent.user}}
                      @oneTimeKeyVisible={{@generatedApiKey}}
                      @onUpdate={{@onUpdateRoles}}
                      @returnId={{@agent.id}}
                      @returnTo="ai_external_agent"
                      @role={{role}}
                      @state={{get this.setup.bot_roles role}}
                    />
                  {{/each}}
                </:actions>
              </SetupRow>
            {{/if}}
          {{/if}}

          {{#let this.setup.bot_roles.admin as |adminRole|}}
            {{#if
              (and
                (eq adminRole.state "absent")
                (not adminRole.pending)
                adminRole.key_audit.count
              )
            }}
              <SetupRow
                @icon="shield-halved"
                @state="--idle"
                @title={{t "setup.roles.recent_audit"}}
              >
                <:detail>
                  <BotRoleKeyAuditLink @audit={{adminRole.key_audit}}>
                    {{botRoleText
                      "created_keys"
                      count=adminRole.key_audit.count
                    }}
                  </BotRoleKeyAuditLink>
                </:detail>
              </SetupRow>
            {{/if}}
          {{/let}}

          <SetupRow
            @icon={{if
              this.setup.api_keys.global
              "circle-check"
              "circle-exclamation"
            }}
            @state={{if this.setup.api_keys.global "--done" "--todo"}}
            @title={{if
              this.setup.api_keys.active
              (t "setup.keys" count=this.setup.api_keys.active)
              (t "no_api_key")
            }}
          >
            <:detail>
              {{#if this.setup.api_keys.active}}
                {{#if this.setup.api_keys.last_used_at}}
                  {{t
                    "api_key_last_used"
                    time=(timeAgo this.setup.api_keys.last_used_at)
                  }}
                {{else}}
                  {{t "api_key_unused"}}
                {{/if}}
                {{#unless this.setup.api_keys.global}}
                  <p class="ai-external-agent-setup__note">{{t
                      "setup.granular_keys"
                    }}</p>
                {{/unless}}
              {{else}}
                {{t "setup.no_key_detail"}}
              {{/if}}
            </:detail>
            <:actions>
              <DButton
                class={{if
                  this.setup.api_keys.global
                  "btn-default"
                  "btn-primary"
                }}
                @action={{@onGenerateKey}}
                @disabled={{or @generatingKey (not this.setup.bot_available)}}
                @icon={{unless this.setup.api_keys.global "key"}}
                @label={{if
                  this.setup.api_keys.active
                  "admin.api.new_key"
                  "discourse_ai.ai_agent.external.setup.generate_key"
                }}
              />
              {{#if @agent.user}}
                <LinkTo
                  class="btn btn-default"
                  @query={{hash
                    username=@agent.user.username
                    created_by_id=null
                    created_from=null
                    created_through=null
                  }}
                  @route="adminApiKeys.index"
                >
                  {{i18n "admin.api.manage_keys"}}
                </LinkTo>
              {{/if}}
            </:actions>
            <:below>
              {{#if @generatedApiKey}}
                <div
                  class="ai-external-agent-setup__generated-key"
                  {{dScrollIntoView @generatedApiKey (hash block="nearest")}}
                >
                  <GeneratedApiKey @apiKey={{hash key=@generatedApiKey}} />
                </div>
              {{/if}}
            </:below>
          </SetupRow>

          <SetupRow
            @icon="circle-info"
            @state="--idle"
            @title={{t "setup.access"}}
          >
            <:detail>
              <div class="ai-external-agent-setup__groups">
                {{#if this.agentGroupNames}}
                  <div>{{t
                      "setup.can_message"
                      groups=this.agentGroupNames
                    }}</div>
                  <div>
                    {{#if this.siteGroupNames}}
                      {{t
                        "setup.can_use_conversations"
                        groups=this.siteGroupNames
                      }}
                    {{else}}
                      {{t "setup.no_conversation_access"}}
                    {{/if}}
                  </div>
                {{else}}
                  {{t "setup.no_bot_access"}}
                {{/if}}
              </div>
            </:detail>
            <:actions>
              <LinkTo
                class="btn btn-default"
                @model="all_results"
                @query={{hash filter="ai_bot_allowed_groups"}}
                @route="adminSiteSettingsCategory"
              >
                {{t "setup.site_setting"}}
              </LinkTo>
            </:actions>
          </SetupRow>

          <AiExternalAgentInstructions @agent={{@agent}} />

          <SetupRow
            class={{if this.setup.last_posted_at "is-posted"}}
            @icon={{if this.setup.last_posted_at "circle-check" "far-circle"}}
            @state={{if this.setup.last_posted_at "--done" "--idle"}}
            @title={{if
              this.setup.last_posted_at
              (t "setup.posted")
              (t "setup.not_posted")
            }}
          >
            <:detail>
              {{#if this.setup.last_posted_at}}
                {{t "setup.last_post" time=(timeAgo this.setup.last_posted_at)}}
              {{else}}
                {{t
                  (if
                    this.setup.api_keys.global
                    "setup.test_message"
                    "setup.test_message_no_key"
                  )
                }}
              {{/if}}
            </:detail>
            <:actions>
              {{! Use a full navigation to pick up the agent and setting just changed in Admin. }}
              <DButton
                class="btn-primary"
                data-auto-route="true"
                @disabled={{not this.talkUrl}}
                @href={{this.talkUrl}}
                @icon="comment"
                @label="discourse_ai.ai_agent.external.setup.talk"
              />
            </:actions>
          </SetupRow>
        </ul>
      </:content>
    </AdminConfigAreaCard>
  </template>
}
