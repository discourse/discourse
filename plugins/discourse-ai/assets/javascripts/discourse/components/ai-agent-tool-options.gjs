import Component from "@glimmer/component";
import { i18n } from "discourse-i18n";
import AiLlmSelector from "./ai-llm-selector.gjs";

function valueOptions(values) {
  return values.map((value) => ({ id: value, name: value }));
}

const FIELD_TYPES = {
  enum: "select",
  llm: "custom",
  boolean: "checkbox",
  text: "textarea",
};

export default class AiAgentToolOptions extends Component {
  get options() {
    return Object.entries(this.args.tool.options).map(([name, option]) => ({
      ...option,
      key: name,
      fieldType: FIELD_TYPES[option.type] ?? "input",
    }));
  }

  <template>
    <@form.Container @format="full" @title={{@tool.name}}>
      <@form.Object
        @name="toolOptions"
        @title={{i18n "discourse_ai.ai_agent.tool_options"}}
        as |toolOptions|
      >
        <toolOptions.Object @name={{@tool.id}} as |options|>
          {{#each this.options as |option|}}
            <options.Field
              @format="full"
              @helpText={{option.description}}
              @name={{option.key}}
              @title={{option.name}}
              @type={{option.fieldType}}
              as |field|
            >
              {{#if (eq option.type "enum")}}
                <field.Control
                  @includeNone={{false}}
                  @options={{valueOptions option.values}}
                  @variant="static"
                />
              {{else if (eq option.type "llm")}}
                <field.Control>
                  <AiLlmSelector
                    class="ai-agent-tool-option-editor__llms"
                    @field={{field}}
                    @llms={{@llms}}
                    @noneLabel="discourse_ai.ai_agent.use_parent_llm"
                    @onChange={{field.set}}
                    @value={{field.value}}
                  />
                </field.Control>
              {{else}}
                <field.Control />
              {{/if}}
            </options.Field>
          {{/each}}
        </toolOptions.Object>
      </@form.Object>
    </@form.Container>
  </template>
}
