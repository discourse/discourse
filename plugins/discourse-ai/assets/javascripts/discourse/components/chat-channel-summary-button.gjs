import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import ChatModalChannelSummary from "./modal/chat-modal-channel-summary.gjs";

export default class ChatChannelSummaryButton extends Component {
  @service chatStateManager;
  @service modal;

  get channel() {
    return this.args.outletArgs?.channel;
  }

  get shouldRender() {
    return Boolean(
      this.channel?.id && !this.chatStateManager.isDrawerCollapsed
    );
  }

  @action
  openSummaryModal() {
    this.modal.show(ChatModalChannelSummary, {
      model: { channel: this.channel },
    });
  }

  <template>
    {{#if this.shouldRender}}
      <DButton
        class="btn-transparent c-navbar__ai-summary-btn"
        @action={{this.openSummaryModal}}
        @ariaLabel="discourse_ai.summarization.chat.title"
        @icon="discourse-sparkles"
        @title="discourse_ai.summarization.chat.title"
      />
    {{/if}}
  </template>
}
