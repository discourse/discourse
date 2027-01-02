import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import optionalService from "discourse/lib/optional-service";
import DButton from "discourse/ui-kit/d-button";
import DEmptyState from "discourse/ui-kit/d-empty-state";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class LivestreamChatDisabled extends Component {
  @service embeddableChat;
  @optionalService chat;

  @tracked isEnabling = false;

  get showCloseButton() {
    if (this.args.inline) {
      return false;
    }

    return !!this.args.onClose || !this.embeddableChat.isMobileModal;
  }

  @action
  close() {
    if (this.args.onClose) {
      this.args.onClose();
      return;
    }

    this.embeddableChat.toggleChatVisibility();
  }

  @action
  async enableChat() {
    if (this.isEnabling || !this.chat) {
      return;
    }

    this.isEnabling = true;

    try {
      await this.chat.enableChat();
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.isEnabling = false;
    }
  }

  <template>
    <div
      class={{dConcatClass
        "livestream-chat-disabled"
        (if
          @inline
          "inline"
          (dConcatClass
            (if this.embeddableChat.isMobileChatVisible "mobile")
            (unless this.embeddableChat.isMobileModal "no-modal-mobile")
          )
        )
      }}
      id="custom-chat-container"
    >
      {{#if this.showCloseButton}}
        <div class="c-navbar-container livestream-chat-close">
          <DButton
            class="btn-transparent no-text c-navbar__close-drawer-button"
            @action={{this.close}}
            @icon="xmark"
            @title="chat.close"
          />
        </div>
      {{/if}}

      <div class="livestream-chat-disabled__content">
        <DEmptyState
          @body={{i18n "discourse_events.livestream.chat.disabled_body"}}
          @ctaAction={{this.enableChat}}
          @ctaDisabled={{this.isEnabling}}
          @ctaIcon="comment"
          @ctaLabel={{i18n "chat.enable"}}
          @icon="comment"
          @identifier="livestream-chat-disabled"
          @title={{i18n "discourse_events.livestream.chat.disabled_title"}}
        />
      </div>
    </div>
  </template>
}
