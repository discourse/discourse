import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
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
  @tracked enabling = false;

  get aiAgents() {
    const { allowed_groups, ai_agents } = this.args.feature;
    return t("notice.ai_agents", {
      count: ai_agents,
      groups: formatExternalAgentGroups(allowed_groups, t("notice.no_one")),
    });
  }

  get modelNames() {
    return formatExternalAgentList(this.args.feature.models);
  }

  @action
  async enable() {
    this.enabling = true;
    try {
      await SiteSetting.update("ai_bot_enabled", true);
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
        <p>
          {{#if @feature.ai_agents}}
            {{this.aiAgents}}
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
          {{else}}
            {{t "notice.no_agents"}}
          {{/if}}
          {{#if @feature.bot_accounts_to_create}}
            {{t "notice.bot_accounts" count=@feature.bot_accounts_to_create}}
          {{/if}}
          {{#if @feature.sidebar_link}}
            {{t "notice.sidebar_link"}}
          {{/if}}
          {{#if @feature.header_button}}
            {{t "notice.header_button"}}
          {{/if}}
        </p>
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
          class="btn btn-default"
          @query={{hash expandModule="bot"}}
          @route="adminPlugins.show.discourse-ai-features.index"
        >{{t "notice.review"}}</LinkTo>
      </div>
    </div>
  </template>
}
