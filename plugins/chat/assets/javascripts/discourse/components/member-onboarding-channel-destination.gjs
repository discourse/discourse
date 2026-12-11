import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import MemberOnboardingChannelChooser from "./member-onboarding-channel-chooser.js";

export default class MemberOnboardingChannelDestination extends Component {
  @service chatApi;

  #channel = tracked(null);

  constructor() {
    super(...arguments);
    this.#loadChannel();
  }

  get content() {
    return this.selectedId && this.#channel.value?.id === this.selectedId
      ? [this.#channel.value]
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
    this.#channel.value = channel;
    this.args.onChange(id ? `/chat/c/${channel.slug || "-"}/${id}` : "");
  }

  async #loadChannel() {
    const id = this.selectedId;
    if (!id) {
      return;
    }
    try {
      const { channel } = await this.chatApi.channel(id);
      if (!this.isDestroying && this.selectedId === id) {
        this.#channel.value = channel;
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
