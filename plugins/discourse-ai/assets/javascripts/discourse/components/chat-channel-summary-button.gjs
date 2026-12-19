import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DButton from "discourse/ui-kit/d-button";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";

export default class ChatChannelSummaryButton extends Component {
  @service chatChannelSummary;
  @service chatStateManager;

  get channel() {
    return this.args.outletArgs?.channel;
  }

  get shouldRender() {
    return Boolean(
      this.channel?.messageListMeta?.can_summarize_chat &&
      !this.chatStateManager.isDrawerCollapsed
    );
  }

  get isActive() {
    return this.chatChannelSummary.isOpenFor(this.channel?.id);
  }

  @action
  toggleSummaryPanel() {
    this.chatChannelSummary.toggle(this.channel.id);
  }

  <template>
    {{#if this.shouldRender}}
      <DButton
        aria-pressed={{if this.isActive "true" "false"}}
        class={{dConcatClass
          "btn-transparent c-navbar__ai-summary-btn"
          (if this.isActive "active")
        }}
        @action={{this.toggleSummaryPanel}}
        @ariaLabel="discourse_ai.summarization.chat.title"
        @icon="discourse-sparkles"
        @title="discourse_ai.summarization.chat.title"
      />
    {{/if}}
  </template>
}
