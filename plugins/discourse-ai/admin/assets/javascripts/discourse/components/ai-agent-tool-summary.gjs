import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import DTooltip from "discourse/float-kit/components/d-tooltip";
import DButton from "discourse/ui-kit/d-button";
import I18n, { i18n } from "discourse-i18n";
import { groupAgentTools } from "../lib/ai-agent-tool-groups.js";

const VISIBLE_GROUPS = 4;
const VISIBLE_TOOLS_PER_GROUP = 3;

export default class AiAgentToolSummary extends Component {
  @tracked showAllGroups = false;
  @tracked expandedGroups = new Set();

  @cached
  get groups() {
    return groupAgentTools(this.args.tools).map((group) => {
      const expanded = this.expandedGroups.has(group.id);
      const count = Math.max(group.tools.length - VISIBLE_TOOLS_PER_GROUP, 0);
      const tools = expanded
        ? group.tools
        : group.tools.slice(0, VISIBLE_TOOLS_PER_GROUP);

      return {
        ...group,
        expanded,
        count,
        unavailableCount: group.tools.filter((tool) => tool.unavailable).length,
        names: new Intl.ListFormat(I18n.currentBcp47Locale, {
          type: "unit",
        }).format(tools.map((tool) => tool.name)),
      };
    });
  }

  @cached
  get selectedTools() {
    return this.args.tools.filter((tool) => !tool.assignmentOnly);
  }

  get mcpToolCount() {
    return this.selectedTools.filter((tool) => tool.mcpServer).length;
  }

  get localGroups() {
    return this.groups.filter((group) => !group.mcpServer);
  }

  get visibleGroups() {
    const localGroups = this.localGroups;
    return [
      ...localGroups.slice(0, VISIBLE_GROUPS),
      ...this.groups.filter((group) => group.mcpServer),
      ...(this.showAllGroups ? localGroups.slice(VISIBLE_GROUPS) : []),
    ];
  }

  get remainingGroups() {
    return Math.max(this.localGroups.length - VISIBLE_GROUPS, 0);
  }

  get forcedToolNames() {
    return new Intl.ListFormat(I18n.currentBcp47Locale, {
      type: "unit",
    }).format(this.args.forcedTools.map((tool) => tool.name));
  }

  @action
  toggleGroup(id) {
    const expandedGroups = new Set(this.expandedGroups);
    if (expandedGroups.has(id)) {
      expandedGroups.delete(id);
    } else {
      expandedGroups.add(id);
    }
    this.expandedGroups = expandedGroups;
  }

  @action
  toggleAllGroups() {
    this.showAllGroups = !this.showAllGroups;
  }

  <template>
    <AdminConfigAreaCard class="ai-agent-tool-summary">
      <:header>
        {{#if this.selectedTools.length}}
          <span class="ai-agent-tool-summary__selection">
            <span>{{i18n
                "discourse_ai.ai_agent.tool_summary.count"
                count=this.selectedTools.length
              }}</span>
            {{#if this.mcpToolCount}}
              <span class="ai-agent-tool-summary__mcp-count">{{i18n
                  "discourse_ai.ai_agent.tool_summary.includes_mcp"
                  count=this.mcpToolCount
                }}</span>
            {{/if}}
          </span>
        {{else}}
          {{i18n "discourse_ai.ai_agent.tool_summary.empty"}}
        {{/if}}
      </:header>
      <:headerAction>
        <DButton
          class="btn-primary ai-agent-tool-summary__manage"
          @action={{@onManage}}
          @label="discourse_ai.ai_agent.tool_summary.manage"
        />
      </:headerAction>

      <:content>
        {{#if @tools.length}}
          <div class="ai-agent-tool-summary__groups">
            <dl class="ai-agent-tool-summary__group-list">
              {{#each this.visibleGroups key="id" as |group|}}
                <div class="ai-agent-tool-summary__group">
                  <dt>
                    {{group.name}}
                    {{#unless group.assignmentOnly}}
                      ·
                      {{group.tools.length}}{{/unless}}
                  </dt>
                  <dd>
                    {{#if group.assignmentOnly}}
                      {{i18n "discourse_ai.ai_agent.tools_modal.mcp_no_tools"}}
                    {{else}}
                      {{group.names}}
                    {{/if}}
                    {{#if group.unavailableCount}}
                      <span>
                        {{i18n
                          "discourse_ai.ai_agent.tool_summary.unavailable"
                          count=group.unavailableCount
                        }}
                      </span>
                    {{/if}}
                    {{#if group.count}}
                      <DButton
                        aria-expanded={{if group.expanded "true" "false"}}
                        class="btn-link ai-agent-tool-summary__disclosure"
                        @action={{fn this.toggleGroup group.id}}
                        @translatedLabel={{if
                          group.expanded
                          (i18n "discourse_ai.ai_agent.tool_summary.fewer")
                          (i18n
                            "discourse_ai.ai_agent.tool_summary.more"
                            count=group.count
                          )
                        }}
                      />
                    {{/if}}
                  </dd>
                </div>
              {{/each}}
            </dl>
            {{#if this.remainingGroups}}
              <DButton
                aria-expanded={{if this.showAllGroups "true" "false"}}
                class="btn-link ai-agent-tool-summary__disclosure"
                @action={{this.toggleAllGroups}}
                @translatedLabel={{if
                  this.showAllGroups
                  (i18n "discourse_ai.ai_agent.tool_summary.fewer_groups")
                  (i18n
                    "discourse_ai.ai_agent.tool_summary.more_groups"
                    count=this.remainingGroups
                  )
                }}
              />
            {{/if}}
          </div>
        {{/if}}

        {{#if this.selectedTools.length}}
          <div class="ai-agent-tool-summary__settings">
            {{#if this.forcedToolNames}}
              <div class="ai-agent-tool-summary__forced">
                {{i18n
                  "discourse_ai.ai_agent.tool_summary.forced"
                  names=this.forcedToolNames
                }}
                {{#if @forcedStrategy}}
                  <span class="ai-agent-tool-summary__forced-strategy">
                    {{@forcedStrategy}}
                  </span>
                {{/if}}
              </div>
            {{/if}}
            <div class="ai-agent-tool-summary__approval">
              {{i18n
                (if
                  @requiresApproval
                  "discourse_ai.ai_agent.tool_summary.approval_required"
                  "discourse_ai.ai_agent.tool_summary.approval_off"
                )
              }}
              <DTooltip
                @content={{i18n "discourse_ai.ai_agent.require_approval_help"}}
                @icon="circle-question"
              />
            </div>
          </div>

          <div class="ai-agent-tool-summary__context-cost">
            {{yield to="contextCost"}}
          </div>
        {{else}}
          {{yield to="contextCost"}}
        {{/if}}
      </:content>
    </AdminConfigAreaCard>
  </template>
}
