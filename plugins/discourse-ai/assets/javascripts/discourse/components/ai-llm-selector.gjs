import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/** Picks a language model. `@field` is the form field it sits in, which names and describes it. */
export default class AiLlmSelector extends Component {
  @service siteSettings;

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        ...attributes
        @ariaLabelledBy={{@field.labelId}}
        @ariaRequired={{if @field.required true false}}
        @clearMode={{if @field.required "never"}}
        @describedBy={{@field.describedBy}}
        @id={{@field.id}}
        @invalid={{if @field.error true false}}
        @noneOption={{not @field.required}}
        @onChange={{@onChange}}
        @options={{@llms}}
        @texts={{hash noneLabel=(i18n "discourse_ai.ai_agent.no_llm_selected")}}
        @value={{@value}}
      />
    {{else}}
      <ComboBox
        ...attributes
        @content={{@llms}}
        @onChange={{@onChange}}
        @options={{hash
          filterable=true
          none="discourse_ai.ai_agent.no_llm_selected"
        }}
        @value={{@value}}
      />
    {{/if}}
  </template>
}
