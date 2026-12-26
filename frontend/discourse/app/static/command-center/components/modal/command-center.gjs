import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import CommandCenter from "discourse/static/command-center/components/command-center";
import DModal, { CLOSE_INITIATED_BY_ESC } from "discourse/ui-kit/d-modal";
import { i18n } from "discourse-i18n";

export default class CommandCenterModal extends Component {
  @service router;

  #beforeCloseHandler = null;

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this.args.closeModal);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeWillChange", this.args.closeModal);
  }

  @action
  beforeClose({ initiatedBy }) {
    if (
      initiatedBy === CLOSE_INITIATED_BY_ESC &&
      this.#beforeCloseHandler?.() === false
    ) {
      return false;
    }

    return true;
  }

  @action
  registerBeforeClose(handler) {
    this.#beforeCloseHandler = handler;
  }

  <template>
    <DModal
      aria-label={{i18n "command_center.modal_title"}}
      class="command-center-modal --quick-palette"
      @beforeClose={{this.beforeClose}}
      @closeModal={{@closeModal}}
      @hideHeader={{true}}
      @inline={{@inline}}
      @title="command_center.modal_title"
    >
      <CommandCenter
        @closeModal={{@closeModal}}
        @composerToolbarEvent={{@model.composerToolbarEvent}}
        @initialQuery={{@model.initialQuery}}
        @initialScope={{@model.initialScope}}
        @registerBeforeClose={{this.registerBeforeClose}}
      />
    </DModal>
  </template>
}
