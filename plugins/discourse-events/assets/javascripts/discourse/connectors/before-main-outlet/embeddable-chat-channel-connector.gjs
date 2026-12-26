import Component from "@glimmer/component";
import { service } from "@ember/service";
import bodyClass from "discourse/helpers/body-class";
import LivestreamChatDisabled from "../../components/livestream/chat-disabled.gjs";
import EmbeddableChatChannel from "../../components/livestream/embeddable-chat-channel.gjs";

export default class EmbedableChatChannelConnector extends Component {
  @service embeddableChat;
  @service siteSettings;
  @service capabilities;

  get mobileViewport() {
    return (
      !this.siteSettings.livestream_enable_modal_chat_on_mobile &&
      !this.capabilities.viewport.lg
    );
  }

  get shouldRender() {
    if (!this.siteSettings.chat_enabled || this.embeddableChat.isZoomRoute) {
      return false;
    }

    return this.embeddableChat.canRenderChatChannel(this.mobileViewport);
  }

  get shouldRenderChatDisabledPrompt() {
    if (!this.siteSettings.chat_enabled || this.embeddableChat.isZoomRoute) {
      return false;
    }

    return this.embeddableChat.canRenderChatDisabledPrompt(this.mobileViewport);
  }

  get useChatDisabledBodyClass() {
    return (
      this.siteSettings.chat_enabled &&
      this.embeddableChat.useLivestreamLayout &&
      this.embeddableChat.chatDisabledInPreferences &&
      this.embeddableChat.isPathAllowed
    );
  }

  <template>
    {{#if this.embeddableChat.useLivestreamLayout}}
      {{bodyClass "livestream-topic"}}
    {{/if}}
    {{#if this.useChatDisabledBodyClass}}
      {{bodyClass "livestream-chat-disabled-in-preferences"}}
    {{/if}}
    {{#if this.shouldRender}}
      <EmbeddableChatChannel
        @chatChannelId={{this.embeddableChat.chatChannelId}}
      />
    {{else if this.shouldRenderChatDisabledPrompt}}
      <LivestreamChatDisabled />
    {{/if}}
  </template>
}
