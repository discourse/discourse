import Component from "@glimmer/component";
import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { makeArray } from "discourse/lib/helpers";
import MultiSelect from "discourse/select-kit/components/multi-select";
import ExpressionWrapper from "./expression-wrapper.gjs";
import OptionsSelect from "./options-select.gjs";

export default class MultiInput extends Component {
  @service siteSettings;

  get value() {
    return makeArray(this.args.field.value);
  }

  get content() {
    return this.value.map((value) => ({ id: value, name: String(value) }));
  }

  @action
  handleChange(values) {
    this.args.field.set(makeArray(values));
  }

  <template>
    <ExpressionWrapper
      @dynamicValueHint={{@dynamicValueHint}}
      @field={{@field}}
      @placeholder={{@placeholder}}
      @schema={{@schema}}
      @session={{@session}}
      @supportsExpression={{@supportsExpression}}
    >
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <OptionsSelect
          @allowCreate={{true}}
          @field={{@field}}
          @multiple={{true}}
          @onChange={{this.handleChange}}
          @options={{this.content}}
          @value={{this.value}}
        />
      {{else}}
        <MultiSelect
          @content={{this.content}}
          @nameProperty="name"
          @onChange={{this.handleChange}}
          @options={{hash allowAny=true}}
          @value={{this.value}}
          @valueProperty="id"
        />
      {{/if}}
    </ExpressionWrapper>
  </template>
}
