import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { getOwner } from "@ember/owner";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { service } from "@ember/service";
import PluginOutlet from "discourse/components/plugin-outlet";
import lazyHash from "discourse/helpers/lazy-hash";
import Navbar from "discourse/plugins/chat/discourse/components/chat/navbar";
import ChatChannel from "discourse/plugins/chat/discourse/components/chat-channel";
import ChatChannelFilter from "discourse/plugins/chat/discourse/components/chat-channel-filter";
import ChatChannelFilterState from "discourse/plugins/chat/discourse/lib/chat-channel-filter-state";

export default class ChatDrawerRoutesChannel extends Component {
  @service chat;
  @service chatStateManager;
  @service chatHistory;
  @service siteSettings;
  @service currentUser;

  @tracked channelFilter = null;

  get filter() {
    return this.channelFilter?.channel === this.args.model?.channel
      ? this.channelFilter
      : null;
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
    this.channelFilter = null;
  }

  @action
  toggleIsFiltering() {
    this.channelFilter = this.filter
      ? null
      : new ChatChannelFilterState(getOwner(this), this.args.model.channel);
  }

  <template>
    <div
      class="c-drawer-routes --channel"
      {{didUpdate this.resetFilter @model.channel}}
    >
      {{#if @model.channel}}
        <Navbar @onClick={{this.chat.toggleDrawer}} as |navbar|>
          {{#if this.filter}}
            <ChatChannelFilter
              @filter={{this.filter}}
              @onClose={{this.toggleIsFiltering}}
            />
          {{else}}
            <navbar.BackButton @route={{this.backBtnRoute}} />
            <navbar.ChannelTitle @channel={{@model.channel}} />
            <navbar.Actions as |a|>
              <a.ThreadsListButton @channel={{@model.channel}} />
              <PluginOutlet
                @name="chat-channel-navbar-actions"
                @outletArgs={{lazyHash channel=@model.channel}}
              />
              <a.ChannelMenu
                @canSearchChat={{this.canSearchChat}}
                @channel={{@model.channel}}
                @onToggleFilter={{this.toggleIsFiltering}}
              />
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
