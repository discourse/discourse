import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DFloatingControlBar from "discourse/ui-kit/d-floating-control-bar";
import { i18n } from "discourse-i18n";
import WorkflowPublishState from "../../lib/workflows/publish-state.js";

export default class VariablesPublishNotice extends Component {
  @service dialog;

  #publishState = new WorkflowPublishState({
    workflow: this.args.workflow,
    dialog: this.dialog,
  });

  get showNotice() {
    return this.#publishState.visible;
  }

  // A workflow that was never published has no live version to go back to.
  get showDiscardButton() {
    return this.#publishState.showDiscardButton;
  }

  @action
  async publish() {
    await this.#publishState.publish();
  }

  @action
  async discard() {
    await this.#publishState.discard();
  }

  <template>
    {{#if this.showNotice}}
      <DFloatingControlBar
        class="workflows-variables-publish-notice"
        @discardLabel={{i18n "discourse_workflows.discard_changes"}}
        @label={{i18n "discourse_workflows.unpublished_changes_message"}}
        @onDiscard={{if this.showDiscardButton this.discard}}
        @onSave={{this.publish}}
        @saveLabel={{i18n "discourse_workflows.publish"}}
      />
    {{/if}}
  </template>
}
