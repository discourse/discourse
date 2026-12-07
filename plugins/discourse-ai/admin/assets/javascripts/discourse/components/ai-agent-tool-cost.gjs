import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import I18n, { i18n } from "discourse-i18n";

const TOOL_TOKEN_THRESHOLD = 2000;
const TOOL_COUNT_THRESHOLD = 5;

export default class AiAgentToolCost extends Component {
  @cached
  get entries() {
    const { forcedTools, tools, mcpServers, subagentTool, toolDiscovery } =
      this.args;
    const forced = new Set(forcedTools);
    const upfrontToolIds = new Set(toolDiscovery?.upfrontToolIds);
    const onDemand = Boolean(toolDiscovery);
    return [
      ...tools
        .toSorted((a, b) => Number(forced.has(b.id)) - Number(forced.has(a.id)))
        .map((tool) => ({ ...tool, upfront: upfrontToolIds.has(tool.id) })),
      ...(subagentTool ? [{ ...subagentTool, upfront: onDemand }] : []),
      ...mcpServers.map((server) => ({
        name: i18n("discourse_ai.ai_agent.mcp_server_cost_name", {
          name: server.name,
        }),
        tokenCount: server.selectedTokenCount,
        toolCount: server.selectedToolCount,
        upfront: onDemand,
      })),
    ];
  }

  @cached
  get upfrontEntries() {
    if (!this.args.toolDiscovery) {
      return this.entries;
    }

    return [
      {
        name: i18n("discourse_ai.ai_agent.tool_summary.discovery_tool"),
        tokenCount: this.args.toolDiscovery.discoveryTokenCount,
        upfront: true,
      },
      ...this.entries.filter((entry) => entry.upfront),
    ];
  }

  get breakdownEntries() {
    if (!this.args.toolDiscovery) {
      return this.entries;
    }

    return [
      ...this.upfrontEntries,
      ...this.entries.filter((entry) => !entry.upfront),
    ];
  }

  get toolCount() {
    return this.entries.reduce(
      (total, entry) => total + (entry.toolCount ?? 1),
      0
    );
  }

  get tokenCount() {
    return this.entries.reduce((total, entry) => total + entry.tokenCount, 0);
  }

  get includesAdditionalTools() {
    return this.toolCount !== this.args.tools.length;
  }

  get formattedTokenCount() {
    return new Intl.NumberFormat(I18n.currentBcp47Locale).format(
      this.tokenCount
    );
  }

  get initialToolCount() {
    return this.upfrontEntries.reduce(
      (total, entry) => total + (entry.toolCount ?? 1),
      0
    );
  }

  get initialTokenCount() {
    return this.upfrontEntries.reduce(
      (total, entry) => total + entry.tokenCount,
      0
    );
  }

  get formattedInitialTokenCount() {
    return new Intl.NumberFormat(I18n.currentBcp47Locale).format(
      this.initialTokenCount
    );
  }

  get warningKey() {
    if (this.initialToolCount >= TOOL_COUNT_THRESHOLD) {
      return "discourse_ai.ai_agent.tool_count_warning";
    }
    if (this.initialTokenCount >= TOOL_TOKEN_THRESHOLD) {
      return "discourse_ai.ai_agent.tool_tokens_warning";
    }
  }

  <template>
    {{#if this.toolCount}}
      <details class="ai-agent-tool-cost">
        <summary class="ai-agent-tool-cost__summary">
          <span>
            {{#if @toolDiscovery}}
              {{i18n
                "discourse_ai.ai_agent.tool_summary.on_demand_estimate"
                tokens=this.formattedInitialTokenCount
              }}
            {{else}}
              {{i18n
                "discourse_ai.ai_agent.tool_summary.context_estimate"
                tokens=this.formattedTokenCount
              }}
            {{/if}}
            {{#if this.includesAdditionalTools}}
              ·
              {{i18n
                "discourse_ai.ai_agent.tool_count_value"
                count=this.initialToolCount
              }}
            {{/if}}
          </span>
          {{dIcon "chevron-down" class="ai-agent-tool-cost__chevron"}}
        </summary>
        {{#if @toolDiscovery}}
          <p>{{i18n
              "discourse_ai.ai_agent.tool_summary.on_demand_cost_explanation"
              tokens=this.formattedTokenCount
            }}</p>
        {{else if this.warningKey}}
          <p class="ai-agent-tool-cost__warning">{{i18n this.warningKey}}</p>
        {{/if}}
        <ul class="ai-agent-tool-cost__entries">
          {{#each this.breakdownEntries as |entry|}}
            <li class="ai-agent-tool-cost__entry">
              <span>{{entry.name}}</span>
              <span
                class={{dConcatClass
                  "ai-agent-tool-cost__tokens"
                  (if entry.upfront "--upfront")
                }}
              >
                {{#if entry.toolCount}}
                  {{i18n
                    "discourse_ai.ai_agent.mcp_server_cost_value"
                    tokens=entry.tokenCount
                    count=entry.toolCount
                  }}
                {{else}}
                  {{i18n
                    "discourse_ai.ai_agent.mcp_server_tokens_only"
                    tokens=entry.tokenCount
                  }}
                {{/if}}
              </span>
            </li>
          {{/each}}
        </ul>
      </details>
    {{/if}}
  </template>
}
