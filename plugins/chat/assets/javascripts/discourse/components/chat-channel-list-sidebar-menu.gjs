import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";
import { MODES } from "discourse/plugins/chat/discourse/components/chat/message-creator/constants";
import {
  CHAT_CHANNEL_LIST_ACTIVE_DAYS,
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
  @service modal;
  @service router;
  @service siteSettings;

  get showCreateChannel() {
    return (
      this.args.data?.showCreateChannel && this.chatGuardian.canCreateChannel()
    );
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

  /**
   * The role of the menu's rows. A `menu` can't hold a select, so with the new selects the menu is
   * a dialog with plain buttons.
   */
  get itemRole() {
    return this.siteSettings.enable_new_select_controls
      ? undefined
      : "menuitem";
  }

  get currentFilter() {
    return this.chatChannelListPreferences.filterFor(this.section);
  }

  get currentSort() {
    return this.chatChannelListPreferences.sortFor(this.section);
  }

  get isSavingFilter() {
    return this.chatChannelListPreferences.isSavingFilterFor(this.section);
  }

  get isSavingSort() {
    return this.chatChannelListPreferences.isSavingSortFor(this.section);
  }

  @cached
  get filterOptions() {
    return Object.entries(FILTER_LABEL_KEYS).map(([id, labelKey]) => ({
      id,
      name: i18n(labelKey),
      description:
        id === CHAT_CHANNEL_LIST_FILTERS.ACTIVE
          ? i18n("chat.channel_list.filter.active_description", {
              days: CHAT_CHANNEL_LIST_ACTIVE_DAYS,
            })
          : undefined,
    }));
  }

  @cached
  get sortOptions() {
    const priorityDescriptionKey =
      this.section === "dms"
        ? "chat.channel_list.sort.priority_description_dms"
        : "chat.channel_list.sort.priority_description";

    return Object.entries(SORT_LABEL_KEYS).map(([id, labelKey]) => ({
      id,
      name: i18n(labelKey),
      description:
        id === CHAT_CHANNEL_LIST_SORTS.PRIORITY
          ? i18n(priorityDescriptionKey)
          : undefined,
    }));
  }

  get currentFilterLabel() {
    return i18n(FILTER_LABEL_KEYS[this.currentFilter]);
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
    return i18n(SORT_LABEL_KEYS[this.currentSort]);
  }

  get currentSortAriaLabel() {
    return i18n("chat.channel_list.options.current_sort", {
      sort: this.currentSortLabel,
    });
  }

  @action
  async pickFilter(filter) {
    const { section, chatChannelListPreferences } = this;
    await this.args.close?.();
    await chatChannelListPreferences.setFilter(section, filter);
  }

  @action
  async pickSort(sort) {
    const { section, chatChannelListPreferences } = this;
    await this.args.close?.();
    await chatChannelListPreferences.setSort(section, sort);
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
            role={{this.itemRole}}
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
            role={{this.itemRole}}
            @action={{this.browseChannels}}
            @label="chat.channels_list_popup.browse"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.showNewMessage}}
        <dropdown.item role="none">
          <DButton
            data-menu-option-id="startDm"
            role={{this.itemRole}}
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
            role={{this.itemRole}}
            @action={{this.openNewGroupChat}}
            @label="chat.direct_messages.new_group"
            @suffixIcon="plus"
          />
        </dropdown.item>
      {{/if}}

      {{#if this.hasTopLevelActions}}
        <dropdown.divider role="none" />
      {{/if}}

      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        {{#if this.showFilter}}
          <dropdown.item role="none">
            <DSelect
              data-menu-option-id="filterChannels"
              @clearMode="never"
              @descriptionField="description"
              @disabled={{this.isSavingFilter}}
              @identifier="chat-channel-list-filter"
              @menuItem={{true}}
              @onSelect={{this.pickFilter}}
              @options={{this.filterOptions}}
              @texts={{hash caption=(i18n "chat.channel_list.options.filter")}}
              @value={{this.currentFilter}}
              @variant="static"
            />
          </dropdown.item>
        {{/if}}

        {{#if this.showSort}}
          <dropdown.item role="none">
            <DSelect
              data-menu-option-id="sortChannels"
              @clearMode="never"
              @descriptionField="description"
              @disabled={{this.isSavingSort}}
              @identifier="chat-channel-list-sort"
              @menuItem={{true}}
              @onSelect={{this.pickSort}}
              @options={{this.sortOptions}}
              @texts={{hash caption=(i18n "chat.channel_list.options.sort")}}
              @value={{this.currentSort}}
              @variant="static"
            />
          </dropdown.item>
        {{/if}}
      {{else}}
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
                <span class="d-button__suffix-icon">{{dIcon
                    "angle-right"
                  }}</span>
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
      {{/if}}
    </DDropdownMenu>
  </template>
}
