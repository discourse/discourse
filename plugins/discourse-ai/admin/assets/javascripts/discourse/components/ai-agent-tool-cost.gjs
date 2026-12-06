import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { trustHTML } from "@ember/template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import I18n, { i18n } from "discourse-i18n";

const MEDIUM_TOKEN_THRESHOLD = 2000;
const HIGH_TOKEN_THRESHOLD = 4000;
const TOOL_COUNT_THRESHOLD = 5;
const TOKEN_SCALE_MAX = 6000;
const TOOL_SCALE_MAX = 7;

function markerPosition(value, maximum) {
  const percent = Math.min(100, (value / maximum) * 100);
  return trustHTML(`--tool-cost-marker-position: ${percent}%`);
}

export default class AiAgentToolCost extends Component {
  @cached
  get entries() {
    const { tools, mcpServers, subagentTool } = this.args;
    return [
      ...tools,
      ...(subagentTool ? [subagentTool] : []),
      ...mcpServers.map((server) => ({
        name: i18n("discourse_ai.ai_agent.mcp_server_cost_name", {
          name: server.name,
        }),
        tokenCount: server.selectedTokenCount,
        toolCount: server.selectedToolCount,
      })),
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

  get tokenMarkerPosition() {
    return markerPosition(this.tokenCount, TOKEN_SCALE_MAX);
  }

  get toolMarkerPosition() {
    return markerPosition(this.toolCount, TOOL_SCALE_MAX);
  }

  get warning() {
    if (this.toolCount >= TOOL_COUNT_THRESHOLD) {
      return {
        title: "discourse_ai.ai_agent.tool_severity_too_many",
        body: "discourse_ai.ai_agent.tool_count_warning",
      };
    }
    if (this.tokenCount >= MEDIUM_TOKEN_THRESHOLD) {
      return {
        title:
          this.tokenCount >= HIGH_TOKEN_THRESHOLD
            ? "discourse_ai.ai_agent.tool_severity_high"
            : "discourse_ai.ai_agent.tool_severity_medium",
        body: "discourse_ai.ai_agent.tool_tokens_warning",
      };
    }
  }

  <template>
    {{#if this.toolCount}}
      <details class="ai-agent-tool-cost">
        <summary>
          {{i18n
            "discourse_ai.ai_agent.tool_summary.context_estimate"
            tokens=this.formattedTokenCount
          }}
          {{#if this.includesAdditionalTools}}
            ·
            {{i18n
              "discourse_ai.ai_agent.tool_count_value"
              count=this.toolCount
            }}
          {{/if}}
          {{#if this.warning}}
            <span class="ai-agent-tool-cost__warning-title">
              {{i18n this.warning.title}}
            </span>
          {{/if}}
          <span aria-hidden="true" class="ai-agent-tool-cost__bar">
            <span
              class="ai-agent-tool-cost__marker --tokens"
              style={{this.tokenMarkerPosition}}
            >{{dIcon "caret-down"}}</span>
            <span
              class="ai-agent-tool-cost__marker --tools"
              style={{this.toolMarkerPosition}}
            >{{dIcon "caret-up"}}</span>
          </span>
        </summary>
        {{#if this.warning}}
          <p class="ai-agent-tool-cost__warning">{{i18n this.warning.body}}</p>
        {{/if}}
        <ul class="ai-agent-tool-cost__entries">
          {{#each this.entries as |entry|}}
            <li class="ai-agent-tool-cost__entry">
              <span>{{entry.name}}</span>
              <span class="ai-agent-tool-cost__tokens">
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
