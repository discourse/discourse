import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import DBottomSheet from "discourse/ui-kit/d-bottom-sheet";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class ControlledExample extends Component {
  @tracked presented = false;

  @action
  setPresented(value) {
    this.presented = value;
  }

  <template>
    <DButton
      class="btn-default"
      @action={{fn this.setPresented true}}
      @label="styleguide.sections.sheets.open_controlled"
    />
    <DBottomSheet
      @onPresentedChange={{this.setPresented}}
      @presented={{this.presented}}
      as |sheet|
    >
      <sheet.Content as |content|>
        <content.Title>{{i18n
            "styleguide.sections.sheets.controlled_content"
          }}</content.Title>
        <content.Trigger @action="dismiss">
          {{i18n "close"}}
        </content.Trigger>
      </sheet.Content>
    </DBottomSheet>
  </template>
}
