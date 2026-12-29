import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { trustHTML } from "@ember/template";
import DColorInput from "discourse/ui-kit/d-color-input";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

const PRESETS = [
  ["chalk-white", "Chalk white", "f4f1ea"],
  ["storm-grey", "Storm grey", "5b6470"],
  ["midnight-blue", "Midnight blue", "1e2a4a"],
  ["racing-green", "Racing green", "1f5132"],
  ["signal-orange", "Signal orange", "f2662b"],
  ["oxblood", "Oxblood", "6b1e2a"],
  ["sand", "Sand", "d8c39a"],
  ["raw-carbon", "Raw carbon", "1a1a1a"],
];

const swatch = (hex) => trustHTML(`--swatch-color: #${hex}`);

export default class FrameColorsSelectExample extends Component {
  @tracked customHex = "7a3fd1";
  @tracked value = "storm-grey";

  /** Rebuilt when the custom colour changes, so its row and the trigger show the new swatch. */
  get colors() {
    return [
      ...PRESETS.map(([id, name, hex]) => ({ id, name, swatch: swatch(hex) })),
      {
        id: "custom",
        name: i18n("styleguide.sections.select.showcases.frame_colors.custom"),
        swatch: swatch(this.customHex),
      },
    ];
  }

  get isCustom() {
    return this.value === "custom";
  }

  @action
  update(value) {
    this.value = value;
  }

  @action
  updateCustom(hex) {
    this.customHex = hex;
  }

  <template>
    <div class="select-showcases__colors">
      <DSelect
        @identifier="sg-frame-colors"
        @onChange={{this.update}}
        @options={{this.colors}}
        @value={{this.value}}
        @variant="button"
      >
        <:selection as |option|>
          <span class="select-examples__row --glyph">
            <span
              aria-hidden="true"
              class="select-showcases__swatch"
              style={{option.record.swatch}}
            ></span>
            {{option.label}}
          </span>
        </:selection>

        <:option as |option|>
          <span class="select-examples__row --glyph">
            <span
              aria-hidden="true"
              class="select-showcases__swatch"
              style={{option.record.swatch}}
            ></span>
            <span class="select-examples__primary">{{option.label}}</span>
          </span>
        </:option>
      </DSelect>

      {{#if this.isCustom}}
        <DColorInput
          aria-label={{i18n
            "styleguide.sections.select.showcases.frame_colors.custom_label"
          }}
          @hashPrefix={{true}}
          @onChange={{this.updateCustom}}
          @value={{this.customHex}}
        />
      {{/if}}
    </div>
  </template>
}
