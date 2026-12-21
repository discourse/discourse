import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import AdminOnboardingBanner from "discourse/components/admin-onboarding/banner";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import Navbar from "discourse/plugins/chat/discourse/components/chat/navbar";
import NavbarActions from "discourse/plugins/chat/discourse/components/chat/navbar/actions";
import NavbarChannelTitle from "discourse/plugins/chat/discourse/components/chat/navbar/channel-title";
import ChatChannelFilter from "discourse/plugins/chat/discourse/components/chat-channel-filter";
import ChatSidePanel from "discourse/plugins/chat/discourse/components/chat-side-panel";
import FullPageChat from "discourse/plugins/chat/discourse/components/full-page-chat";
import ChatChannelFilterState from "discourse/plugins/chat/discourse/lib/chat-channel-filter-state";

const ChannelActions = <template>
  <NavbarActions as |a|>
    <a.ThreadsListButton @channel={{@channel}} />
    <PluginOutlet
      @name="chat-channel-navbar-actions"
      @outletArgs={{lazyHash channel=@channel}}
    />
    <a.ChannelMenu
      @canSearchChat={{@canSearchChat}}
      @channel={{@channel}}
      @onToggleFilter={{@onToggleFilter}}
    />
    <a.OpenDrawerButton />
  </NavbarActions>
</template>;

export default class ChatRoutesChannel extends Component {
  @service site;
  @service siteSettings;
  @service chat;
  @service chatHistory;
  @service chatStateManager;
  @service chatTrackingStateManager;
  @service currentUser;
  @service mobileTabBar;

  @tracked channelFilter = null;

  get headerNavbarSlot() {
    return this.mobileTabBar.enabled
      ? this.chatStateManager.headerNavbarSlot
      : null;
  }

  get filter() {
    return this.channelFilter?.channel === this.args.channel
      ? this.channelFilter
      : null;
  }

  get canSearchChat() {
    return this.currentUser && this.siteSettings.chat_search_enabled;
  }

  get getChannelsRoute() {
    if (this.chatHistory.previousRoute?.name === "chat.browse") {
      return "chat.browse";
    } else if (
      this.chatHistory.previousRoute?.name === "chat.starred-channels"
    ) {
      return "chat.starred-channels";
    } else if (this.args.channel.isDirectMessageChannel) {
      return "chat.direct-messages";
    } else {
      return "chat.channels";
    }
  }

  get otherChannelsUrgentCount() {
    return this.chatTrackingStateManager.allChannelUrgentCount({
      exclude: this.args.channel,
    });
  }

  get otherChannelsMentionCount() {
    return this.chatTrackingStateManager.allChannelMentionCount({
      exclude: this.args.channel,
    });
  }

  get otherChannelsUnreadCount() {
    return this.chatTrackingStateManager.publicChannelUnreadCount({
      exclude: this.args.channel,
    });
  }

  get otherChannelsHasUnreadThreads() {
    return this.chatTrackingStateManager.hasUnreadThreads({
      exclude: this.args.channel,
    });
  }

  @action
  resetFilter() {
    this.channelFilter = null;
  }

  @action
  toggleIsFiltering() {
    this.channelFilter = this.filter
      ? null
      : new ChatChannelFilterState(getOwner(this), this.args.channel);
    this.chat.activeMessage = null;
  }

  <template>
    <div
      class={{dConcatClass
        "c-routes --channel"
        (if this.headerNavbarSlot "--navbar-in-header")
      }}
      {{didUpdate this.resetFilter @channel}}
    >
      {{#if this.headerNavbarSlot}}
        {{#in-element this.headerNavbarSlot insertBefore=null}}
          <nav class="c-navbar">
            {{#if this.filter}}
              <ChatChannelFilter
                @filter={{this.filter}}
                @onClose={{this.toggleIsFiltering}}
              />
            {{else}}
              <NavbarChannelTitle @channel={{@channel}} />
              <ChannelActions
                @canSearchChat={{this.canSearchChat}}
                @channel={{@channel}}
                @onToggleFilter={{this.toggleIsFiltering}}
              />
            {{/if}}
          </nav>
        {{/in-element}}
      {{else}}
        <Navbar as |navbar|>
          {{#if this.filter}}
            <ChatChannelFilter
              @filter={{this.filter}}
              @onClose={{this.toggleIsFiltering}}
            />
          {{else if this.site.mobileView}}
            <navbar.BackButton
              @hasUnreadThreads={{this.otherChannelsHasUnreadThreads}}
              @mentionCount={{this.otherChannelsMentionCount}}
              @route={{this.getChannelsRoute}}
              @unreadCount={{this.otherChannelsUnreadCount}}
              @urgentCount={{this.otherChannelsUrgentCount}}
            />
          {{/if}}
          {{#unless this.filter}}
            <navbar.ChannelTitle @channel={{@channel}} />
            <ChannelActions
              @canSearchChat={{this.canSearchChat}}
              @channel={{@channel}}
              @onToggleFilter={{this.toggleIsFiltering}}
            />
          {{/unless}}
        </Navbar>
      {{/if}}

      <FullPageChat
        @channel={{@channel}}
        @filter={{this.filter}}
        @targetMessageId={{@targetMessageId}}
      >
        <:aboveMessages>
          {{#if this.siteSettings.enable_site_owner_onboarding}}
            <AdminOnboardingBanner @location="chat_channel" />
          {{/if}}
        </:aboveMessages>
      </FullPageChat>
    </div>

    <ChatSidePanel>
      {{outlet}}
    </ChatSidePanel>
  </template>
}
