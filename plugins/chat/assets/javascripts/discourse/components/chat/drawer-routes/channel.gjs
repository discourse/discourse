import Component from "@glimmer/component";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import Navbar from "discourse/plugins/chat/discourse/components/chat/navbar";
import ChatChannel from "discourse/plugins/chat/discourse/components/chat-channel";
import ChatChannelFilter from "discourse/plugins/chat/discourse/components/chat-channel-filter";

export default class ChatDrawerRoutesChannel extends Component {
  @service chat;
  @service chatStateManager;
  @service chatHistory;
  @service siteSettings;
  @service currentUser;

  willDestroy() {
    super.willDestroy(...arguments);
    this.chatStateManager.closeChannelSearch();
  }

  get filter() {
    return this.chatStateManager.channelSearchFor(this.args.model?.channel);
  }

  get canSearchChat() {
    return this.currentUser && this.siteSettings.chat_search_enabled;
  }

  get backBtnRoute() {
    if (this.chatHistory.previousRoute?.name === "chat.browse") {
      return "chat.browse";
    } else if (
      this.chatHistory.previousRoute?.name === "chat.starred-channels"
    ) {
      return "chat.starred-channels";
    } else if (this.args.model?.channel?.isDirectMessageChannel) {
      return "chat.direct-messages";
    } else {
      return "chat.channels";
    }
  }

  @action
  resetFilter() {
    this.chatStateManager.closeChannelSearch();
  }

  @action
  toggleIsFiltering() {
    this.chatStateManager.toggleChannelSearch(this.args.model.channel);
  }

  <template>
    <div
      class="c-drawer-routes --channel"
      {{didUpdate this.resetFilter @model.channel}}
    >
      {{#if @model.channel}}
        <Navbar
          @onClick={{unless this.filter this.chat.toggleDrawer}}
          as |navbar|
        >
          {{#if this.filter}}
            <ChatChannelFilter
              @filter={{this.filter}}
              @onClose={{this.toggleIsFiltering}}
            />
          {{else}}
            <navbar.BackButton @route={{this.backBtnRoute}} />
            <navbar.ChannelTitle @channel={{@model.channel}} />
            <navbar.Actions as |a|>
              {{#if this.canSearchChat}}
                <a.Filter @onToggleFilter={{this.toggleIsFiltering}} />
              {{/if}}
              <PluginOutlet
                @name="chat-channel-navbar-actions"
                @outletArgs={{lazyHash channel=@model.channel}}
              />
              <a.PinnedMessagesButton @channel={{@model.channel}} />
              <a.ChannelMenu @channel={{@model.channel}} />
              {{! Don't add new buttons directly to this header: add them to
              ChannelMenu, which groups them in the More menu on mobile. Threads
              must stay the last action, followed only by the window controls. }}
              <a.ThreadsListButton @channel={{@model.channel}} />
              <a.ToggleDrawerButton />
              <a.FullPageButton />
              <a.CloseDrawerButton />
            </navbar.Actions>
          {{/if}}
        </Navbar>

        {{#if this.chatStateManager.isDrawerExpanded}}
          <div class="chat-drawer-content">
            {{#each (array @model.channel) as |channel|}}
              <ChatChannel
                @channel={{channel}}
                @disableKeystrokeCapture={{true}}
                @filter={{this.filter}}
                @targetMessageId={{readonly @params.messageId}}
              />
            {{/each}}
          </div>
        {{/if}}
      {{/if}}
    </div>
  </template>
}
