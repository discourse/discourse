import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { service } from "@ember/service";
import MultiSelect from "discourse/select-kit/components/multi-select";
import DSelect from "discourse/ui-kit/select/d-select";

/** Picks several records. `@field` is the form field it sits in, which names and describes it. */
export default class AiToolSelector extends Component {
  @service siteSettings;

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        @ariaLabelledBy={{@field.labelId}}
        @createUnresolvedRecord={{@createUnresolvedRecord}}
        @describedBy={{@field.describedBy}}
        @disabled={{@disabled}}
        @id={{@field.id}}
        @invalid={{if @field.error true false}}
        @multiple={{true}}
        @onChange={{@onChange}}
        @options={{@content}}
        @value={{@value}}
      />
    {{else}}
      <MultiSelect
        @content={{@content}}
        @onChange={{@onChange}}
        @options={{hash filterable=true allowAny=false disabled=@disabled}}
        @value={{@value}}
      />
    {{/if}}
  </template>
}
