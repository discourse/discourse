import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DFloatingControlBar from "discourse/ui-kit/d-floating-control-bar";
import { i18n } from "discourse-i18n";
import WorkflowPublishState from "../../lib/workflows/publish-state.js";

export default class PublishBanner extends Component {
  @service dialog;

  #publishState = new WorkflowPublishState({
    workflow: this.args.workflow,
    dialog: this.dialog,
    onDiscard: this.args.onDiscard,
  });

  get showBanner() {
    return this.#publishState.visible;
  }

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
    {{#if this.showBanner}}
      <DFloatingControlBar
        class="workflows-publish-banner"
        @discardLabel={{i18n "discourse_workflows.discard_changes"}}
        @inline={{true}}
        @label={{i18n "discourse_workflows.unpublished_changes_message"}}
        @onDiscard={{if this.showDiscardButton this.discard}}
        @onSave={{this.publish}}
        @saveLabel={{i18n "discourse_workflows.publish"}}
      />
    {{/if}}
  </template>
}
