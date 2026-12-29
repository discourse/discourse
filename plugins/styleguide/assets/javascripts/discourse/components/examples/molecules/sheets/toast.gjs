import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import { i18n } from "discourse-i18n";

export default class ToastExample extends Component {
  @service dialog;
  @service toasts;

  @action
  exampleToastAction() {
    this.dialog.alert(i18n("styleguide.sections.sheets.action_message"));
  }

  @action
  showToast() {
    this.toasts.success({
      showProgressBar: true,
      data: {
        cancel: { label: i18n("cancel") },
        action: {
          label: i18n("styleguide.sections.sheets.toast_action"),
          onClick: this.exampleToastAction,
        },
        title: i18n("styleguide.sections.sheets.toast_title"),
        message: i18n("styleguide.sections.sheets.toast_message"),
      },
    });
  }

  <template>
    <DButton
      class="btn-default"
      @action={{this.showToast}}
      @label="styleguide.sections.sheets.show_toast"
    />
  </template>
}
