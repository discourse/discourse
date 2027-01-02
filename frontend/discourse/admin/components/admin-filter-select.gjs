import Component from "@glimmer/component";
import { service } from "@ember/service";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import DSelect from "discourse/ui-kit/select/d-select";

// A dropdown beside the search of `DFilterControls`, in its `inlineFilters`
// block, for the lists that have several. `@options` are { id, name }.
export default class AdminFilterSelect extends Component {
  @service siteSettings;

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        class={{dConcatClass "admin-filter-select" (if @active "--active")}}
        ...attributes
        @clearMode="never"
        @onChange={{@onChange}}
        @options={{@options}}
        @texts={{hash ariaLabel=@label}}
        @value={{@value}}
        @variant="static"
      />
    {{else}}
      <DNativeSelect
        aria-label={{@label}}
        class={{dConcatClass "admin-filter-select" (if @active "--active")}}
        ...attributes
        @includeNone={{false}}
        @onChange={{@onChange}}
        @value={{@value}}
        as |select|
      >
        {{#each @options as |option|}}
          <select.Option @value={{option.id}}>{{option.name}}</select.Option>
        {{/each}}
      </DNativeSelect>
    {{/if}}
  </template>
}
