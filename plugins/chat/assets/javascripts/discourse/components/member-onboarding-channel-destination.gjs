import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import DSelect from "discourse/ui-kit/select/d-select";
import { selectOption } from "discourse/ui-kit/select/select-engine";
import { i18n } from "discourse-i18n";

export default class MemberOnboardingChannelDestination extends Component {
  @service chatApi;

  get selectedId() {
    const match = this.args.value
      ?.split(/[?#]/)[0]
      .match(/^\/chat\/c\/(?:[^/]+\/)?(\d+)(?:\/|$)/);
    return match ? Number(match[1]) : null;
  }

  @action
  async load(filter) {
    const { channels } = await ajax("/chat/api/channels", {
      data: { filter, status: "open" },
    });
    return channels.map((channel) => selectOption(channel, { icon: "d-chat" }));
  }

  @action
  async resolveChannel(id) {
    const { channel } = await this.chatApi.channel(id);
    return channel;
  }

  @action
  selectChannel(id, channel) {
    this.args.onChange(id ? `/chat/c/${channel.slug || "-"}/${id}` : "");
  }

  <template>
    <DSelect
      @clearMode="button"
      @disabled={{@disabled}}
      @icon={{if this.selectedId "d-chat"}}
      @id={{@id}}
      @labelField="title"
      @load={{this.load}}
      @onChange={{this.selectChannel}}
      @resolveValue={{this.resolveChannel}}
      @texts={{hash ariaLabel=(i18n "chat.member_onboarding.link_type")}}
      @value={{this.selectedId}}
    />
  </template>
}
