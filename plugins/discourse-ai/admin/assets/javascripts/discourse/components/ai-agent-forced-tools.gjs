import { i18n } from "discourse-i18n";
import AiToolSelector from "discourse/plugins/discourse-ai/discourse/components/ai-tool-selector";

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
          @disabled={{@disabled}}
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
      <field.Control @includeNone={{false}} as |select|>
        {{#each @strategies as |strategy|}}
          <select.Option
            @value={{strategy.id}}
          >{{strategy.name}}</select.Option>
        {{/each}}
      </field.Control>
    </@form.Field>
  {{/if}}
</template>;

export default AiAgentForcedTools;
