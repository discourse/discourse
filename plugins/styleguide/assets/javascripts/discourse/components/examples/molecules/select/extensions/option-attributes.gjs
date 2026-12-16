import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { BIRDS } from "../../../../../lib/select-fixtures.js";

/**
 * What a plugin registers at boot to flag rare birds. `optionAttributes` adds a class and a
 * title to a row's element; it can't change what the option is or does.
 *
 * @param {object} selects - the extension registry.
 */
export function flagRareBirds(selects) {
  selects.forIdentifier("sg-ext-attributes", (spec) =>
    spec.optionAttributes((attributes, { record }) => {
      if (record.count < 50) {
        attributes.classes.push("select-examples__rare");
        attributes.title = i18n(
          "styleguide.sections.select.extensions.attributes_rare"
        );
      }
    })
  );
}

export default class OptionAttributesExtensionExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-ext-attributes"
      @labelField="label"
      @onChange={{this.onChange}}
      @options={{BIRDS}}
      @texts={{hash
        placeholder=(i18n "styleguide.sections.select.placeholders.choose_bird")
      }}
      @value={{this.value}}
      @valueField="slug"
    />
  </template>
}
