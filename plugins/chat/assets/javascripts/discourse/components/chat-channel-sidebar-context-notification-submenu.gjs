import Component from "@glimmer/component";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dConcatClass from "discourse/ui-kit/helpers/d-concat-class";
import { i18n } from "discourse-i18n";

export default class ChatChannelSidebarContextNotificationSubmenu extends Component {
  @service chatApi;

  get channel() {
    return this.args.data.channel;
  }

  @action
  isItemSelected(item) {
    return this.channel.currentUserMembership.notificationLevel === item;
  }

  @action
  async changePushNotifications(setting) {
    try {
      const result =
        await this.chatApi.updateCurrentUserChannelNotificationsSettings(
          this.channel.id,
          {
            notification_level: setting,
          }
        );
      this.channel.currentUserMembership.notificationLevel =
        result.membership.notification_level;
    } catch (err) {
      popupAjaxError(err);
    }
    this.args.close();
    this.args.data.closeAll?.();
  }

  /**
   * Left steps back out of the submenu, the same way Escape does.
   *
   * @param {KeyboardEvent} event - A key pressed inside the submenu.
   */
  @action
  closeOnLeft(event) {
    if (event.key !== "ArrowLeft") {
      return;
    }

    event.preventDefault();
    // Closing hands focus back to the entry this was opened from.
    this.args.close();
  }

  <template>
    <DDropdownMenu
      aria-label={{i18n "chat.channel_settings.notification_settings_context"}}
      role="menu"
      {{on "keydown" this.closeOnLeft}}
      as |dropdown|
    >
      <dropdown.item role="none">
        <DButton
          aria-checked={{if (this.isItemSelected "never") "true" "false"}}
          class={{dConcatClass
            "chat-channel-sidebar-link-menu__notification-level-never"
            (if (this.isItemSelected "never") "-selected")
          }}
          role="menuitemradio"
          @action={{this.changePushNotifications "never"}}
          @label="chat.notification_levels.never"
          @title="chat.notification_levels.never"
        />
      </dropdown.item>

      <dropdown.item role="none">
        <DButton
          aria-checked={{if (this.isItemSelected "mention") "true" "false"}}
          class={{dConcatClass
            "chat-channel-sidebar-link-menu__notification-level-mention"
            (if (this.isItemSelected "mention") "-selected")
          }}
          role="menuitemradio"
          @action={{this.changePushNotifications "mention"}}
          @label="chat.notification_levels.mention"
          @title="chat.notification_levels.mention"
        />
      </dropdown.item>

      <dropdown.item role="none">
        <DButton
          aria-checked={{if (this.isItemSelected "always") "true" "false"}}
          class={{dConcatClass
            "chat-channel-sidebar-link-menu__notification-level-always"
            (if (this.isItemSelected "always") "-selected")
          }}
          role="menuitemradio"
          @action={{this.changePushNotifications "always"}}
          @label="chat.notification_levels.always"
          @title="chat.notification_levels.always"
        />
      </dropdown.item>
    </DDropdownMenu>
  </template>
}
