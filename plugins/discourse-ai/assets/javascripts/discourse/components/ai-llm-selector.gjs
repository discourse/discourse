import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

/**
 * Picks a language model. `@field` is the form field it sits in, which names and describes it.
 * `@noneLabel` is the key of the text that says what is used without a model. It is a choice in the
 * list; without it, an optional field has a clear button.
 */
export default class AiLlmSelector extends Component {
  @service siteSettings;

  get clearMode() {
    if (this.args.field?.required) {
      return "never";
    }
    return this.offersNone ? "keyboard" : "button";
  }

  get noneLabel() {
    return this.args.noneLabel ?? "discourse_ai.ai_agent.no_llm_selected";
  }

  get offersNone() {
    return Boolean(this.args.noneLabel) && !this.args.field?.required;
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        ...attributes
        @ariaLabelledBy={{@field.labelId}}
        @ariaRequired={{if @field.required true false}}
        @clearMode={{this.clearMode}}
        @describedBy={{@field.describedBy}}
        @id={{@field.id}}
        @invalid={{if @field.error true false}}
        @noneOption={{this.offersNone}}
        @onChange={{@onChange}}
        @options={{@llms}}
        @texts={{hash
          noneLabel=(i18n this.noneLabel)
          placeholder=(i18n this.noneLabel)
        }}
        @value={{@value}}
      />
    {{else}}
      <ComboBox
        ...attributes
        @content={{@llms}}
        @onChange={{@onChange}}
        @options={{hash filterable=true none=this.noneLabel}}
        @value={{@value}}
      />
    {{/if}}
  </template>
}
