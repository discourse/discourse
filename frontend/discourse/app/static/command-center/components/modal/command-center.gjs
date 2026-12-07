import Component from "@glimmer/component";
import { service } from "@ember/service";
import CommandCenter from "discourse/static/command-center/components/command-center";
import DModal from "discourse/ui-kit/d-modal";

export default class CommandCenterModal extends Component {
  @service router;

  constructor() {
    super(...arguments);
    this.router.on("routeWillChange", this.args.closeModal);
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.router.off("routeWillChange", this.args.closeModal);
  }

  <template>
    <DModal
      class="command-center-modal --quick-palette"
      @closeModal={{@closeModal}}
      @hideHeader={{true}}
      @inline={{@inline}}
      @title="command_center.modal_title"
    >
      <CommandCenter
        @closeModal={{@closeModal}}
        @initialQuery={{@model.initialQuery}}
        @initialScope={{@model.initialScope}}
      />
    </DModal>
  </template>
}
