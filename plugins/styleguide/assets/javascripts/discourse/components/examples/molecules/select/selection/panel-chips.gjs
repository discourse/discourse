import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { FLEET } from "../../../../../lib/select-fixtures.js";

export default class PanelChipsSelectExample extends Component {
  @tracked value = [301, 309, 303];

  @action
  onChange(value) {
    this.value = value;
  }

  <template>
    <DSelect
      @identifier="sg-panel-chips"
      @labelField="name"
      @multiple={{true}}
      @onChange={{this.onChange}}
      @options={{FLEET}}
      @panelChips={{true}}
      @texts={{hash
        ariaLabel=(i18n "styleguide.sections.select.panel_chips_label")
        placeholder=(i18n
          "styleguide.sections.select.placeholders.follow_spacecraft"
        )
      }}
      @value={{this.value}}
      @variant="button"
    />
  </template>
}
