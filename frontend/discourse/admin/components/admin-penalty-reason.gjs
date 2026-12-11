import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import withEventValue from "discourse/helpers/with-event-value";
import ComboBox from "discourse/select-kit/components/combo-box";
import DTextField from "discourse/ui-kit/d-text-field";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const CUSTOM_REASON_KEY = "custom";

const REASON_KEYS = [
  "not_listening_to_staff",
  "consuming_staff_time",
  "combative",
  "in_wrong_place",
  "no_constructive_purpose",
  CUSTOM_REASON_KEY,
];

export default class AdminPenaltyReason extends Component {
  @service siteSettings;

  @tracked selectedReason = CUSTOM_REASON_KEY;
  @tracked customReason = "";

  reasons = REASON_KEYS.map((key) => ({
    id: key,
    name: i18n(`admin.user.suspend_reasons.${key}`),
  }));

  get isCustomReason() {
    return this.selectedReason === CUSTOM_REASON_KEY;
  }

  @action
  setSelectedReason(value) {
    this.selectedReason = value;
    this.#updateReason();
  }

  @action
  setCustomReason(value) {
    this.customReason = value;
    this.#updateReason();
  }

  // The key is a second argument so callers that only take the text keep working.
  #updateReason() {
    if (this.isCustomReason) {
      this.args.onChangeReason(this.customReason, null);
    } else {
      this.args.onChangeReason(
        i18n(`admin.user.suspend_reasons.${this.selectedReason}`),
        this.selectedReason
      );
    }
  }

  <template>
    <div class="penalty-reason-controls">
      {{#if (eq @penaltyType "suspend")}}
        <label class="suspend-reason-title" id="suspend-reason-title">{{i18n
            "admin.user.suspend_reason_title"
          }}</label>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="suspend-reason"
            @ariaLabelledBy="suspend-reason-title"
            @clearMode="never"
            @onChange={{this.setSelectedReason}}
            @options={{this.reasons}}
            @value={{this.selectedReason}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            class="suspend-reason"
            @content={{this.reasons}}
            @onChange={{this.setSelectedReason}}
            @value={{this.selectedReason}}
          />
        {{/if}}

        {{#if this.isCustomReason}}
          <DTextField
            class="suspend-reason"
            @onChangeImmediate={{this.setCustomReason}}
            @value={{this.customReason}}
          />
        {{/if}}
      {{else if (eq @penaltyType "silence")}}
        <label class="silence-reason-title" id="silence-reason-title">{{i18n
            "admin.user.silence_reason_title"
          }}</label>

        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelect
            class="silence-reason"
            @ariaLabelledBy="silence-reason-title"
            @clearMode="never"
            @onChange={{this.setSelectedReason}}
            @options={{this.reasons}}
            @value={{this.selectedReason}}
            @variant="static"
          />
        {{else}}
          <ComboBox
            class="silence-reason"
            @content={{this.reasons}}
            @onChange={{this.setSelectedReason}}
            @value={{this.selectedReason}}
          />
        {{/if}}

        {{#if this.isCustomReason}}
          <DTextField
            class="silence-reason"
            @onChangeImmediate={{this.setCustomReason}}
            @placeholderKey="admin.user.silence_reason_placeholder"
            @value={{this.customReason}}
          />
        {{/if}}
      {{/if}}
    </div>

    {{yield}}

    <div class="penalty-message-controls">
      <label>{{i18n
          (if
            (eq @penaltyType "silence")
            "admin.user.silence_notice_message"
            "admin.user.suspend_message"
          )
        }}</label>
      <textarea
        class="suspend-message"
        placeholder={{i18n
          (if
            (eq @penaltyType "silence")
            "admin.user.silence_notice_message_placeholder"
            "admin.user.suspend_message_placeholder"
          )
        }}
        value={{@message}}
        {{on "input" (withEventValue @onChangeMessage)}}
      />
    </div>
  </template>
}
