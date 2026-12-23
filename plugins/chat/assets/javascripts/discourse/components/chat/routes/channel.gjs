import Component from "@glimmer/component";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import AdminOnboardingBanner from "discourse/components/admin-onboarding/banner";
import HeaderDropdown from "discourse/components/header/dropdown";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import Navbar from "discourse/plugins/chat/discourse/components/chat/navbar";
import NavbarActions from "discourse/plugins/chat/discourse/components/chat/navbar/actions";
import NavbarChannelTitle from "discourse/plugins/chat/discourse/components/chat/navbar/channel-title";
import ChatChannelFilter from "discourse/plugins/chat/discourse/components/chat-channel-filter";
import ChatSidePanel from "discourse/plugins/chat/discourse/components/chat-side-panel";
import FullPageChat from "discourse/plugins/chat/discourse/components/full-page-chat";

const ChannelActions = <template>
  <NavbarActions as |a|>
    {{#if @canSearchChat}}
      {{#if @inSiteHeader}}
        {{! The site header's own search icon, searching this channel }}
        <ul class="icons d-header-icons c-header__search">
          <HeaderDropdown
            class="search-dropdown"
            @icon="magnifying-glass"
            @onClick={{@onToggleFilter}}
            @title="chat.search.channel_aria_label"
          />
        </ul>
      {{else}}
        <a.Filter @onToggleFilter={{@onToggleFilter}} />
      {{/if}}
    {{/if}}

    <PluginOutlet
      @name="chat-channel-navbar-actions"
      @outletArgs={{lazyHash channel=@channel}}
    />
    {{! Don't add new buttons directly to this header: add them to ChannelMenu,
    which groups them in the More menu on mobile. Threads must stay the last
    action, followed only by the More menu on mobile and the window controls. }}
    {{#if @mobileView}}
      <a.ThreadsListButton @channel={{@channel}} />
      <a.ChannelMenu @channel={{@channel}} />
    {{else}}
      <a.PinnedMessagesButton @channel={{@channel}} />
      <a.ChannelMenu @channel={{@channel}} />
      <a.ThreadsListButton @channel={{@channel}} />
    {{/if}}
    <a.OpenDrawerButton />
  </NavbarActions>
</template>;

export default class ChatRoutesChannel extends Component {
  @service site;
  @service siteSettings;
  @service chatHistory;
  @service chatStateManager;
  @service chatTrackingStateManager;
  @service currentUser;
  @service mobileTabBar;

  willDestroy() {
    super.willDestroy(...arguments);
    this.chatStateManager.closeChannelSearch();
  }

  get headerNavbarSlot() {
    return this.mobileTabBar.enabled
      ? this.chatStateManager.headerNavbarSlot
      : null;
  }

  get filter() {
    return this.chatStateManager.channelSearchFor(this.args.channel);
  }

  get navbarFilter() {
    return this.chatStateManager.channelSearchSlot ? null : this.filter;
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
    this.chatStateManager.closeChannelSearch();
  }

  @action
  toggleIsFiltering() {
    this.chatStateManager.toggleChannelSearch(this.args.channel);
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
                @inSiteHeader={{true}}
                @mobileView={{this.site.mobileView}}
                @onToggleFilter={{this.toggleIsFiltering}}
              />
            {{/if}}
          </nav>
        {{/in-element}}
      {{else}}
        <Navbar as |navbar|>
          {{#if this.navbarFilter}}
            <ChatChannelFilter
              @filter={{this.navbarFilter}}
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
          {{#unless this.navbarFilter}}
            <navbar.ChannelTitle @channel={{@channel}} />
            <ChannelActions
              @canSearchChat={{this.canSearchChat}}
              @channel={{@channel}}
              @mobileView={{this.site.mobileView}}
              @onToggleFilter={{this.toggleIsFiltering}}
            />
          {{/unless}}
        </Navbar>
      {{/if}}

      {{#if this.chatStateManager.channelSearchSlot}}
        {{#if this.filter}}
          {{#in-element
            this.chatStateManager.channelSearchSlot insertBefore=null
          }}
            <ChatChannelFilter
              @filter={{this.filter}}
              @onClose={{this.toggleIsFiltering}}
            />
          {{/in-element}}
        {{/if}}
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
