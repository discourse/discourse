import Component from "@glimmer/component";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import ChannelTitle from "discourse/plugins/chat/discourse/components/channel-title";

export default class ChatNavbarChannelTitle extends Component {
  @service chatStateManager;

  get shouldLinkToSettings() {
    return (
      this.chatStateManager.isDrawerExpanded ||
      this.chatStateManager.isFullPageActive
    );
  }

  get infoRoute() {
    const channel = this.args.channel;

    if (channel.isOpen && channel.currentUserMembership.following) {
      return "chat.channel.info.preferences";
    }

    return "chat.channel.info.settings";
  }

  <template>
    {{#if @channel}}
      {{#if this.shouldLinkToSettings}}
        <LinkTo
          class="c-navbar__channel-title"
          @models={{@channel.routeModels}}
          @route={{this.infoRoute}}
        >
          <ChannelTitle @channel={{@channel}} />
        </LinkTo>
      {{else}}
        <div class="c-navbar__channel-title">
          <ChannelTitle @channel={{@channel}} />
        </div>
      {{/if}}
    {{/if}}
  </template>
}
