import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import { i18n } from "discourse-i18n";
import { formatMuteEnd } from "discourse/plugins/chat/discourse/lib/chat-mute-durations";
import ChatChannelSidebarContextMuteSubmenu from "./chat-channel-sidebar-context-mute-submenu.gjs";
import ChatChannelSidebarContextNotificationSubmenu from "./chat-channel-sidebar-context-notification-submenu.gjs";

export default class ChatChannelSidebarContextMenu extends Component {
  @service chatApi;
  @service chat;
  @service menu;
  @service router;
  @service chatChannelsManager;
  @service currentUser;

  get channel() {
    return this.args.data.channel;
  }

  get currentUserMembership() {
    return this.channel?.currentUserMembership;
  }

  get isTogglingStarred() {
    return this.chatChannelsManager.isUpdatingStarred(this.channel);
  }

  get starIcon() {
    return this.currentUserMembership?.starred ? "star" : "far-star";
  }

  get starLabel() {
    return this.currentUserMembership?.starred
      ? "chat.channel_settings.unstar_channel"
      : "chat.channel_settings.star_channel";
  }

  get mutedUntil() {
    if (!this.currentUserMembership?.mutedUntil) {
      return;
    }

    return formatMuteEnd(
      this.currentUserMembership.mutedUntil,
      this.currentUser
    );
  }

  get leaveLabel() {
    return this.channel.isDirectMessageChannel
      ? "chat.channel_settings.close_channel"
      : "chat.channel_settings.leave_channel";
  }

  @action
  async toggleStarred() {
    const channel = this.channel;
    const menuIdentifier = channel.isDirectMessageChannel
      ? "chat-direct-message-channel-menu"
      : "chat-channel-menu";
    const menu = this.menu;

    await this.chatChannelsManager.toggleStarred(channel, {
      beforeUpdate: () => menu.close(menuIdentifier),
    });
  }

  @action
  async leaveChannel() {
    try {
      if (this.channel.isDirectMessageChannel) {
        await this.chat.unfollowChannel(this.channel);
      } else {
        await this.chatApi.leaveChannel(this.channel.id);
      }
      this.currentUser.custom_fields.last_chat_channel_id = null;

      this.args.close();
      this.chatChannelsManager.remove(this.channel);

      if (this.chatChannelsManager.publicMessageChannels.length) {
        return this.router.transitionTo(
          "chat.channel",
          ...this.chatChannelsManager.publicMessageChannels[0].routeModels
        );
      } else if (this.chatChannelsManager.directMessageChannels.length) {
        return this.router.transitionTo(
          "chat.channel",
          ...this.chatChannelsManager.directMessageChannels[0].routeModels
        );
      } else {
        return this.router.transitionTo("chat.browse");
      }
    } catch (err) {
      popupAjaxError(err);
    }
  }

  @action
  async unmuteChannel() {
    try {
      const result =
        await this.chatApi.updateCurrentUserChannelNotificationsSettings(
          this.channel.id,
          { muted: false }
        );
      this.currentUserMembership.muted = result.membership.muted;
      this.currentUserMembership.mutedUntil = null;
    } catch (err) {
      popupAjaxError(err);
    } finally {
      this.args.close();
    }
  }

  @action
  async navigateToSettings() {
    try {
      await this.router.transitionTo(
        "chat.channel.info.settings",
        ...this.channel.routeModels
      );
    } finally {
      this.args.close();
    }
  }

  @action
  openNotificationSettings(_actionParam, event) {
    this.menu.show(event.target, {
      identifier: "chat-channel-menu-notification-submenu",
      component: ChatChannelSidebarContextNotificationSubmenu,
      // The panel holds only the menu itself, so the float does not
      // announce itself as a dialog around it.
      contentRole: "none",
      // Opening it from the keyboard should land in it.
      autofocus: true,
      modalForMobile: true,
      placement: "right-start",
      offset: { mainAxis: 10, crossAxis: -5 },
      // Closing the submenu is not finishing with the menu: Escape steps back
      // to the entry it came from, and only a choice closes both.
      data: { channel: this.channel, closeAll: () => this.args.close() },
    });
  }

  @action
  openMuteSettings(_actionParam, event) {
    this.menu.show(event.target, {
      identifier: "chat-channel-menu-mute-submenu",
      component: ChatChannelSidebarContextMuteSubmenu,
      // The panel holds only the menu itself, so the float does not
      // announce itself as a dialog around it.
      contentRole: "none",
      // Opening it from the keyboard should land in it.
      autofocus: true,
      modalForMobile: true,
      placement: "right-start",
      offset: { mainAxis: 10, crossAxis: -5 },
      // Closing the submenu is not finishing with the menu: Escape steps back
      // to the entry it came from, and only a choice closes both.
      data: { channel: this.channel, closeAll: () => this.args.close() },
    });
  }

  <template>
    <DDropdownMenu
      aria-label={{i18n "chat.channel_menu_for" channel=this.channel.title}}
      class="chat-channel-sidebar-link-menu"
      role="menu"
      as |dropdown|
    >
      <dropdown.item role="none">
        <DButton
          aria-haspopup="menu"
          class="chat-channel-sidebar-link-menu__open-notification-settings"
          role="menuitem"
          @action={{this.openNotificationSettings}}
          @forwardEvent={{true}}
          @icon="bell"
          @label="chat.channel_settings.notification_settings_context"
          @suffixIcon="angle-right"
          @title="chat.channel_settings.notification_settings_context"
        />
      </dropdown.item>
      <dropdown.item role="none">
        {{#if this.currentUserMembership.muted}}
          <DButton
            class="chat-channel-sidebar-link-menu__unmute-channel"
            role="menuitem"
            @action={{this.unmuteChannel}}
            @icon="bell"
            @label="chat.settings.unmute"
          >
            {{#if this.mutedUntil}}
              <span class="chat-channel-sidebar-link-menu__muted-until">
                {{i18n "chat.settings.muted_until_hint" until=this.mutedUntil}}
              </span>
            {{/if}}
          </DButton>
        {{else}}
          <DButton
            aria-haspopup="menu"
            class="chat-channel-sidebar-link-menu__open-mute-settings"
            role="menuitem"
            @action={{this.openMuteSettings}}
            @forwardEvent={{true}}
            @icon="bell-slash"
            @label="chat.settings.mute"
            @suffixIcon="angle-right"
            @title="chat.settings.mute"
          />
        {{/if}}
      </dropdown.item>
      <dropdown.item role="none">
        <DButton
          class="chat-channel-sidebar-link-menu__channel-settings"
          role="menuitem"
          @action={{this.navigateToSettings}}
          @icon="gear"
          @label="chat.channel_settings.title"
          @title="chat.channel_settings.title"
        />
      </dropdown.item>
      <dropdown.item role="none">
        <DButton
          class="chat-channel-sidebar-link-menu__star-channel"
          role="menuitem"
          @action={{this.toggleStarred}}
          @disabled={{this.isTogglingStarred}}
          @icon={{this.starIcon}}
          @label={{this.starLabel}}
          @title={{this.starLabel}}
        />
      </dropdown.item>
      <dropdown.item role="none">
        <DButton
          class="chat-channel-sidebar-link-menu__leave-channel --danger"
          role="menuitem"
          @action={{this.leaveChannel}}
          @icon="xmark"
          @label={{this.leaveLabel}}
          @title={{this.leaveLabel}}
        />
      </dropdown.item>
    </DDropdownMenu>
  </template>
}
