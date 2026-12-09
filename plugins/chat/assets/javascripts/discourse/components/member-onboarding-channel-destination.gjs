import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import MemberOnboardingChannelChooser from "./member-onboarding-channel-chooser.js";

export default class MemberOnboardingChannelDestination extends Component {
  @tracked _channel = null;

  constructor() {
    super(...arguments);
    this.#loadChannel();
  }

  get content() {
    return this.selectedId && this._channel?.id === this.selectedId
      ? [this._channel]
      : [];
  }

  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/chat\/c\/(?:[^/]+\/)?(\d+)(?:\/|$)/);
    return match ? Number(match[1]) : null;
  }

  @action
  selectChannel(id, channel) {
    this._channel = channel;
    this.args.onChange(id ? `/chat/c/${channel.slug || "-"}/${id}` : "");
  }

  async #loadChannel() {
    const id = this.selectedId;
    if (!id) {
      return;
    }
    try {
      const { channel } = await ajax(`/chat/api/channels/${id}`);
      if (!this.isDestroying && this.selectedId === id) {
        this._channel = channel;
      }
    } catch (error) {
      popupAjaxError(error);
    }
  }

  <template>
    <MemberOnboardingChannelChooser
      @content={{this.content}}
      @disabled={{@disabled}}
      @id={{@id}}
      @onChange={{this.selectChannel}}
      @options={{hash
        headerAriaLabel=(i18n "chat.member_onboarding.link_type")
      }}
      @value={{this.selectedId}}
    />
  </template>
}
