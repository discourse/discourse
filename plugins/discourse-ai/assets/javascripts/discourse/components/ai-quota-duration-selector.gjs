import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const DURATION_PRESETS = [
  {
    id: "3600",
    seconds: 3600,
    nameKey: "discourse_ai.llms.quotas.durations.hour",
  },
  {
    id: "21600",
    seconds: 21600,
    nameKey: "discourse_ai.llms.quotas.durations.six_hours",
  },
  {
    id: "86400",
    seconds: 86400,
    nameKey: "discourse_ai.llms.quotas.durations.day",
  },
  {
    id: "604800",
    seconds: 604800,
    nameKey: "discourse_ai.llms.quotas.durations.week",
  },
  { id: "custom", nameKey: "discourse_ai.llms.quotas.durations.custom" },
];

export default class DurationSelector extends Component {
  @service siteSettings;

  @tracked selectedPresetId = "86400"; // Default to 1 day
  @tracked customHours = null;

  constructor() {
    super(...arguments);
    const seconds = this.args.value;
    const preset = DURATION_PRESETS.find((p) => p.seconds === seconds);
    if (preset) {
      this.selectedPresetId = preset.id;
    } else {
      this.selectedPresetId = "custom";
      this.customHours = Math.round(seconds / 3600);
    }
  }

  get presetOptions() {
    return DURATION_PRESETS.map((preset) => ({
      id: preset.id,
      name: i18n(preset.nameKey),
      seconds: preset.seconds,
    }));
  }

  get isCustom() {
    return this.selectedPresetId === "custom";
  }

  get currentDurationSeconds() {
    if (this.isCustom) {
      return this.customHours ? this.customHours * 3600 : 0;
    } else {
      return parseInt(this.selectedPresetId, 10);
    }
  }

  @action
  onPresetChange(value) {
    this.selectedPresetId = value;
    this.updateValue();
  }

  @action
  onCustomHoursChange(event) {
    this.customHours = parseInt(event.target.value, 10);
    this.updateValue();
  }

  updateValue() {
    if (this.args.onChange) {
      this.args.onChange(this.currentDurationSeconds);
    }
  }

  <template>
    <div class="duration-selector" ...attributes>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          class="duration-selector__preset"
          @ariaLabelledBy={{@field.labelId}}
          @clearMode="never"
          @describedBy={{@field.describedBy}}
          @id={{@field.id}}
          @invalid={{if @field.error true false}}
          @onChange={{this.onPresetChange}}
          @options={{this.presetOptions}}
          @value={{this.selectedPresetId}}
          @variant="static"
        />
      {{else}}
        <ComboBox
          class="duration-selector__preset"
          @content={{this.presetOptions}}
          @onChange={{this.onPresetChange}}
          @value={{this.selectedPresetId}}
        />
      {{/if}}

      {{#if this.isCustom}}
        <div class="duration-selector__custom">
          <input
            class="duration-selector__hours-input"
            min="1"
            type="number"
            value={{this.customHours}}
            {{on "input" this.onCustomHoursChange}}
          />
          <span class="duration-selector__hours-label">
            {{i18n "discourse_ai.llms.quotas.hours"}}
          </span>
        </div>
      {{/if}}
    </div>
  </template>
}
