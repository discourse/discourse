import Component from "@glimmer/component";
import { array, hash } from "@ember/helper";
import { LinkTo } from "@ember/routing";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import formatUsername from "discourse/helpers/format-username";
import { relativeAge } from "discourse/lib/formatter";
import getURL from "discourse/lib/get-url";
import { slugify } from "discourse/lib/utilities";
import DButton from "discourse/ui-kit/d-button";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import {
  externalAgentText as t,
  formatExternalAgentGroups,
} from "../lib/external-ai-agent.js";
import AiExternalAgentNotice from "./ai-external-agent-notice.gjs";

const SetupRow = <template>
  <li class="ai-external-agent-setup__item" ...attributes>
    <span class="ai-external-agent-setup__icon {{@state}}">{{dIcon
        @icon
      }}</span>
    <div class="ai-external-agent-setup__body">
      <div class="ai-external-agent-setup__title">{{@title}}</div>
      <div class="ai-external-agent-setup__detail">{{yield to="detail"}}</div>
    </div>
    {{#if (has-block "actions")}}
      <div class="ai-external-agent-setup__actions">{{yield to="actions"}}</div>
    {{/if}}
  </li>
</template>;

function timeAgo(timestamp) {
  return relativeAge(new Date(timestamp), {
    format: "medium-with-ago",
    wrapInSpan: false,
  });
}

export default class AiExternalAgentSetup extends Component {
  get setup() {
    return this.args.agent.setup;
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
    const {
      name,
      enabled,
      allow_personal_messages: messagesAllowed,
    } = this.args.agent;
    if (
      this.setup.feature_enabled &&
      this.setup.bot_available &&
      this.setup.api_keys.global &&
      enabled &&
      messagesAllowed
    ) {
      const agent = encodeURIComponent(slugify(name) || name);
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
              <:detail>
                {{t "setup.feature_on_detail"}}
                {{#if (and @showRefreshNote @feature.sidebar_link)}}
                  <p class="ai-external-agent-setup__note">{{t
                      "notice.refresh"
                    }}</p>
                {{/if}}
              </:detail>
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
                  @route="adminUser"
                >@{{formatUsername @agent.user.username}}</LinkTo>
              {{/if}}
              {{#if this.setup.bot_available}}
                {{t "setup.account_detail" level=this.setup.trust_level}}
              {{else}}
                {{t "bot_unavailable"}}
              {{/if}}
            </:detail>
          </SetupRow>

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
                  @query={{hash username=@agent.user.username}}
                  @route="adminApiKeys.index"
                >
                  {{i18n "admin.api.manage_keys"}}
                </LinkTo>
              {{/if}}
            </:actions>
          </SetupRow>

          <SetupRow
            @icon="circle-info"
            @state="--idle"
            @title={{t "setup.access"}}
          >
            <:detail>
              <div class="ai-external-agent-setup__groups">
                <div>
                  {{t "setup.mention_or_message"}}
                  {{or this.agentGroupNames (t "setup.no_access")}}
                </div>
                <div>
                  {{t "setup.ai_conversations"}}
                  {{#if (and this.agentGroupNames this.siteGroupNames)}}
                    {{t
                      "setup.combined_groups"
                      agent_groups=this.agentGroupNames
                      site_groups=this.siteGroupNames
                    }}
                  {{else}}
                    {{t "setup.no_access"}}
                  {{/if}}
                </div>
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

          <SetupRow
            class={{if this.setup.last_replied_at "is-connected"}}
            @icon={{if this.setup.last_replied_at "circle-check" "far-circle"}}
            @state={{if this.setup.last_replied_at "--done" "--idle"}}
            @title={{if
              this.setup.last_replied_at
              (t "setup.connected")
              (t "setup.not_connected")
            }}
          >
            <:detail>
              {{#if this.setup.last_replied_at}}
                {{t
                  "setup.last_reply"
                  time=(timeAgo this.setup.last_replied_at)
                }}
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
