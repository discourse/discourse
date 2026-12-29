import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

export default class GlyphSelectExample extends Component {
  @tracked value = null;

  items = BIRDS.map((bird) => ({
    ...bird,
    usesLabel: i18n("styleguide.sections.select.content.glyph_uses", {
      count: bird.count,
      formatted: new Intl.NumberFormat().format(bird.count),
    }),
  }));

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-content-glyph"
      @labelField="label"
      @onChange={{this.onChange}}
      @options={{this.items}}
      @texts={{hash
        placeholder=(i18n
          "styleguide.sections.select.content.glyph_placeholder"
        )
      }}
      @value={{this.value}}
      @valueField="slug"
    >
      <:option as |option|>
        <span class="select-examples__row --glyph">
          {{dIcon option.record.icon}}
          <span class="select-examples__primary">{{option.label}}</span>
          <span class="select-examples__meta">{{option.record.usesLabel}}</span>
        </span>
      </:option>
    </DSelect>
  </template>
}
