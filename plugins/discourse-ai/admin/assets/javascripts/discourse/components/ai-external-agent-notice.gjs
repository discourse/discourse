import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import SiteSetting from "discourse/admin/models/site-setting";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DInterpolatedTranslation from "discourse/ui-kit/d-interpolated-translation";
import {
  externalAgentText as t,
  formatExternalAgentGroups,
  formatExternalAgentList,
} from "../lib/external-ai-agent.js";

export default class AiExternalAgentNotice extends Component {
  @service adminFeatureToggles;

  @tracked enabling = false;

  get modelNames() {
    return formatExternalAgentList(this.args.feature.models);
  }

  @action
  async enable() {
    this.enabling = true;
    try {
      await SiteSetting.update("ai_bot_enabled", true);
      this.adminFeatureToggles.saved({ ai_bot_enabled: true });
      await this.args.onEnable();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.enabling = false;
    }
  }

  <template>
    <div
      class="ai-external-agent-notice {{if @connecting 'alert alert-warning'}}"
      ...attributes
    >
      <div class="ai-external-agent-notice__text">
        <strong>{{t "notice.title"}}</strong>
        <p>{{if @connecting (t "notice.connecting") (t "notice.connected")}}</p>
        {{#if (not @feature.allowed_groups.length)}}
          <p>{{t "notice.no_conversation_groups"}}</p>
        {{else if @feature.ai_agents}}
          <p>
            {{t
              "notice.agents_for_audience"
              count=@feature.ai_agents
              groups=(formatExternalAgentGroups @feature.allowed_groups)
            }}
            {{#if @feature.models.length}}
              {{t
                "notice.models"
                models=this.modelNames
                count=@feature.ai_agents
              }}
            {{else}}
              <DInterpolatedTranslation
                @key="discourse_ai.ai_agent.external.notice.no_models"
                @options={{hash count=@feature.ai_agents}}
                as |Placeholder|
              >
                <Placeholder @name="model"><LinkTo
                    @route="adminPlugins.show.discourse-ai-models"
                  >{{t "notice.model"}}</LinkTo></Placeholder>
              </DInterpolatedTranslation>
            {{/if}}
          </p>
          <ul>
            {{#each @feature.agent_groups as |group|}}
              <li>{{t
                  "notice.agents_for_group"
                  count=group.count
                  group=(or group.full_name group.name)
                }}</li>
            {{/each}}
          </ul>
        {{else}}
          <p>{{t "notice.no_agents"}}</p>
        {{/if}}
        {{#if
          (and
            @feature.allowed_groups.length
            (or @feature.sidebar_link @feature.header_button)
          )
        }}
          <p>{{t "notice.navigation_link"}}</p>
        {{/if}}
        {{#if @feature.bot_accounts_to_create}}
          <p>{{t
              "notice.bot_accounts"
              count=@feature.bot_accounts_to_create
            }}</p>
        {{/if}}
      </div>
      <div class="ai-external-agent-notice__actions">
        {{#if @feature.can_enable}}
          <DButton
            class="btn-primary"
            @action={{this.enable}}
            @disabled={{this.enabling}}
            @label="discourse_ai.ai_agent.external.notice.enable"
          />
        {{/if}}
        <LinkTo
          @query={{hash expandModule="bot"}}
          @route="adminPlugins.show.discourse-ai-features.index"
        >{{t "notice.review"}}</LinkTo>
      </div>
    </div>
  </template>
}
