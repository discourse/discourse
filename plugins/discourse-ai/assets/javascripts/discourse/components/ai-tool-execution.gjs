import { concat } from "@ember/helper";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="ai-tool-execution" role="status">
    {{i18n
      (concat "discourse_ai.ai_tool_approval.execution." @execution.status)
    }}
    {{#if @execution.theme_name}}
      <div>{{@execution.theme_name}}</div>
    {{else if @execution.error}}
      <div>{{@execution.error}}</div>
    {{/if}}
  </div>
  {{#if
    (and
      @refresh
      (or
        (eq @execution.status "pending")
        (eq @execution.status "running")
        (eq @execution.status "unknown")
      )
    )
  }}
    <DButton
      class="btn-flat"
      @action={{@refresh}}
      @label="discourse_ai.ai_tool_approval.execution.refresh"
    />
  {{/if}}
</template>
