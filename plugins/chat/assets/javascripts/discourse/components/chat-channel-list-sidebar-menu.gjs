import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";
import { MODES } from "discourse/plugins/chat/discourse/components/chat/message-creator/constants";
import {
  CHAT_CHANNEL_LIST_FILTERS,
  CHAT_CHANNEL_LIST_SORTS,
} from "discourse/plugins/chat/discourse/lib/chat-constants";
import ChatChannelListFilterMenu from "./chat-channel-list-filter-menu.gjs";
import ChatChannelListSortMenu from "./chat-channel-list-sort-menu.gjs";

const FILTER_LABEL_KEYS = {
  [CHAT_CHANNEL_LIST_FILTERS.ALL]: "chat.channel_list.filter.all",
  [CHAT_CHANNEL_LIST_FILTERS.ACTIVE]: "chat.channel_list.filter.active",
  [CHAT_CHANNEL_LIST_FILTERS.UNREAD]: "chat.channel_list.filter.unread",
  [CHAT_CHANNEL_LIST_FILTERS.MENTIONS]: "chat.channel_list.filter.mentions",
};

const SORT_LABEL_KEYS = {
  [CHAT_CHANNEL_LIST_SORTS.ALPHABETICAL]: "chat.channel_list.sort.alphabetical",
  [CHAT_CHANNEL_LIST_SORTS.RECENT_ACTIVITY]:
    "chat.channel_list.sort.recent_activity",
  [CHAT_CHANNEL_LIST_SORTS.PRIORITY]: "chat.channel_list.sort.priority",
};

/**
 * Shared menu for the chat sidebar section header cog buttons. Each section
 * passes the options it supports via `data`:
 *
 * - Channels: `{ showCreateChannel: true, showBrowse: true, showFilter: true, showSort: true }`
 * - Starred: `{ showFilter: true, showSort: true }`
 * - Direct messages: `{ showNewMessage: true, showFilter: true, showSort: true }`
 */
export default class ChatChannelListSidebarMenu extends Component {
  @service chat;
  @service chatChannelListPreferences;
  @service chatGuardian;
  @service currentUser;
  @service modal;
  @service router;

  get showCreateChannel() {
    return this.args.data?.showCreateChannel && this.currentUser?.staff;
  }

  get showBrowse() {
    return this.args.data?.showBrowse;
  }

  get showFilter() {
    return this.args.data?.showFilter;
  }

  get showSort() {
    return this.args.data?.showSort;
  }

  get showNewMessage() {
    return this.args.data?.showNewMessage && this.chat.userCanDirectMessage;
  }

  get showNewGroupChat() {
    return this.showNewMessage && this.chatGuardian.canUseGroupChat();
  }

  get hasTopLevelActions() {
    return this.showCreateChannel || this.showBrowse || this.showNewMessage;
  }

  get currentFilterLabel() {
    return i18n(
      FILTER_LABEL_KEYS[this.chatChannelListPreferences.filterFor(this.section)]
    );
  }

  get currentFilterAriaLabel() {
    return i18n("chat.channel_list.options.current_filter", {
      filter: this.currentFilterLabel,
    });
  }

  get section() {
    return this.args.data?.section ?? "channels";
  }

  get currentSortLabel() {
    return i18n(
      SORT_LABEL_KEYS[this.chatChannelListPreferences.sortFor(this.section)]
    );
  }

  get currentSortAriaLabel() {
    return i18n("chat.channel_list.options.current_sort", {
      sort: this.currentSortLabel,
    });
  }

  @action
  async openCreateChannel() {
    await this.args.close?.();
    this.modal.show(
      () =>
        import("discourse/plugins/chat/discourse/components/chat/modal/create-channel")
    );
  }

  @action
  async openNewGroupChat() {
    await this.args.close?.();
    this.modal.show(
      () =>
        import("discourse/plugins/chat/discourse/components/chat/modal/new-message"),
      {
        model: { initialMode: MODES.new_group },
      }
    );
  }

  @action
  async openNewMessage() {
    await this.args.close?.();
    this.modal.show(
      () =>
        import("discourse/plugins/chat/discourse/components/chat/modal/new-message")
    );
  }

  @action
  async browseChannels() {
    await this.args.close?.();
    await this.router.transitionTo("chat.browse.open");
  }

  <template>
    <DDropdownMenu
      class="chat-channel-list-options-menu"
      role="none"
      ...attributes
      as |dropdown|
    >
      {{#if this.showCreateChannel}}
        <dropdown.item role="none">
          <DButton
            data-menu-option-id="createChannel"
            role="menuitem"
            @action={{this.openCreateChannel}}
            @label="chat.channels_list_popup.create"
            @suffixIcon="plus"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.showBrowse}}
        <dropdown.item role="none">
          <DButton
            data-menu-option-id="browseChannels"
            role="menuitem"
            @action={{this.browseChannels}}
            @label="chat.channels_list_popup.browse"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.showNewMessage}}
        <dropdown.item role="none">
          <DButton
            data-menu-option-id="startDm"
            role="menuitem"
            @action={{this.openNewMessage}}
            @label="chat.direct_messages.new"
            @suffixIcon="plus"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.showNewGroupChat}}
        <dropdown.item role="none">
          <DButton
            data-menu-option-id="startGroupChat"
            role="menuitem"
            @action={{this.openNewGroupChat}}
            @label="chat.direct_messages.new_group"
            @suffixIcon="plus"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.hasTopLevelActions}}
        <dropdown.divider role="none" />
      {{/if}}

      {{#if this.showFilter}}
        <dropdown.subheader role="presentation">
          {{i18n "chat.channel_list.options.filter"}}
        </dropdown.subheader>

        <dropdown.item role="none">
          <DMenu
            aria-haspopup="menu"
            data-menu-option-id="filterChannels"
            role="menuitem"
            @ariaLabel={{this.currentFilterAriaLabel}}
            @contentRole="menu"
            @groupIdentifier="chat-channel-list-options-submenu"
            @identifier="chat-channel-list-filter-menu"
            @label={{this.currentFilterLabel}}
            @modalForMobile={{true}}
            @offset={{hash mainAxis=10 crossAxis=-5}}
            @placement="right-start"
          >
            <:trigger>
              <span class="d-button__suffix-icon">{{dIcon "angle-right"}}</span>
            </:trigger>
            <:content as |submenu|>
              <ChatChannelListFilterMenu
                @closeParent={{@close}}
                @closeSubmenu={{submenu.close}}
                @section={{this.section}}
              />
            </:content>
          </DMenu>
        </dropdown.item>
      {{/if}}

      {{#if this.showSort}}
        <dropdown.subheader role="presentation">
          {{i18n "chat.channel_list.options.sort"}}
        </dropdown.subheader>

        <dropdown.item role="none">
          <DMenu
            aria-haspopup="menu"
            data-menu-option-id="sortChannels"
            role="menuitem"
            @ariaLabel={{this.currentSortAriaLabel}}
            @contentRole="menu"
            @groupIdentifier="chat-channel-list-options-submenu"
            @identifier="chat-channel-list-sort-menu"
            @label={{this.currentSortLabel}}
            @modalForMobile={{true}}
            @offset={{hash mainAxis=10 crossAxis=-5}}
            @placement="right-start"
          >
            <:trigger>
              <span class="d-button__suffix-icon">
                {{dIcon "angle-right"}}
              </span>
            </:trigger>
            <:content as |submenu|>
              <ChatChannelListSortMenu
                @closeParent={{@close}}
                @closeSubmenu={{submenu.close}}
                @section={{this.section}}
              />
            </:content>
          </DMenu>
        </dropdown.item>
      {{/if}}
    </DDropdownMenu>
  </template>
}
