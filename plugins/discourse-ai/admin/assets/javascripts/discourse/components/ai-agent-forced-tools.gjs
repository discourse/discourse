import { i18n } from "discourse-i18n";
import AiToolSelector from "discourse/plugins/discourse-ai/discourse/components/ai-tool-selector";

/** Names a held tool this site doesn't offer. */
function unavailableTool(id) {
  return { id, name: id };
}

const AiAgentForcedTools = <template>
  {{#if @availableTools.length}}
    <@form.Field
      @format="large"
      @name="forcedTools"
      @title={{i18n "discourse_ai.ai_agent.forced_tools"}}
      @tooltip={{i18n "discourse_ai.ai_agent.tools_modal.forced_help"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <AiToolSelector
          @content={{@availableTools}}
          @createUnresolvedRecord={{unavailableTool}}
          @disabled={{@disabled}}
          @field={{field}}
          @onChange={{field.set}}
          @value={{field.value}}
        />
      </field.Control>
    </@form.Field>
  {{/if}}

  {{#if @forcedTools.length}}
    <@form.Field
      @format="large"
      @name="forced_tool_count"
      @title={{i18n "discourse_ai.ai_agent.forced_tool_strategy"}}
      @type="select"
      as |field|
    >
      <field.Control
        @includeNone={{false}}
        @options={{@strategies}}
        @variant="static"
      />
    </@form.Field>
  {{/if}}
</template>;

export default AiAgentForcedTools;
