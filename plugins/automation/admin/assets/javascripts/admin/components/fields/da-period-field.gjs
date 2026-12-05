import { tracked } from "@glimmer/tracking";
import { Input } from "@ember/component";
import { hash } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { trackedObject } from "@ember/reactive/collections";
import { next } from "@ember/runloop";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class PeriodField extends BaseField {
  @service siteSettings;

  @tracked interval = 1;
  @tracked frequency = null;

  constructor() {
    super(...arguments);

    next(() => {
      if (!this.args.field.metadata.value) {
        this.args.field.metadata.value = trackedObject({
          interval: 1,
          frequency: null,
        });
      }

      this.interval = this.args.field.metadata.value.interval;
      this.frequency = this.args.field.metadata.value.frequency;
    });
  }

  get recurringLabel() {
    return i18n("discourse_automation.triggerables.recurring.every");
  }

  get replacedContent() {
    return (this.args.field?.extra?.content || []).map((r) => {
      return {
        id: r.id,
        name: i18n(r.name),
      };
    });
  }

  @action
  mutInterval(event) {
    this.args.field.metadata.value.interval = event.target.value;
  }

  @action
  mutFrequency(value) {
    this.args.field.metadata.value.frequency = value;
    this.frequency = value;
  }

  <template>
    <div class="field period-field control-group">
      <DAFieldLabel @field={{@field}} @label={{@label}} />

      <div class="controls">
        {{this.recurringLabel}}

        <Input
          defaultValue="1"
          disabled={{@field.isDisabled}}
          required={{@field.isRequired}}
          @type="number"
          @value={{this.interval}}
          {{on "input" this.mutInterval}}
        />

        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            @ariaRequired={{@field.isRequired}}
            @clearMode="never"
            @disabled={{@field.isDisabled}}
            @onChange={{this.mutFrequency}}
            @options={{this.replacedContent}}
            @texts={{hash ariaLabel=@label}}
            @value={{this.frequency}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            @content={{this.replacedContent}}
            @onChange={{this.mutFrequency}}
            @options={{hash allowAny=false disabled=@field.isDisabled}}
            @required={{@field.isRequired}}
            @value={{this.frequency}}
          />
        {{/if}}

        <DAFieldDescription @description={{@description}} />
      </div>
    </div>
  </template>
}
