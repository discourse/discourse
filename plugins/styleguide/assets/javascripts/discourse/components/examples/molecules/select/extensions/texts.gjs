import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MOUNTAINS } from "../../../../../lib/select-fixtures.js";

/**
 * What a theme registers at boot to reword one select and change its caret. The call site
 * below sets no texts of its own, so every text shown comes from this `config` step.
 *
 * @param {object} selects - the extension registry.
 */
export function rewordSummitPicker(selects) {
  selects.forIdentifier("sg-ext-texts", (spec) =>
    spec.config(() => ({
      caretIcon: "angles-down",
      texts: {
        placeholder: i18n(
          "styleguide.sections.select.extensions.texts_placeholder"
        ),
        noResults: i18n(
          "styleguide.sections.select.extensions.texts_no_results"
        ),
      },
    }))
  );
}

export default class TextsExtensionExample extends Component {
  @tracked value = null;

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-ext-texts"
      @onChange={{this.onChange}}
      @options={{MOUNTAINS}}
      @value={{this.value}}
    />
  </template>
}
