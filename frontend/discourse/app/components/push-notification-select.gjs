import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import { popupAjaxError } from "discourse/lib/ajax-error";
import ComboBox from "discourse/select-kit/components/combo-box";
import DButton from "discourse/ui-kit/d-button";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default class PushNotificationSelect extends Component {
  @service desktopNotifications;
  @service siteSettings;

  @tracked level;

  constructor() {
    super(...arguments);
    this.level = this.args.model.user_option.push_notification_level;
  }

  get chatAvailable() {
    return (
      this.siteSettings.chat_enabled && this.args.model.user_option.chat_enabled
    );
  }

  get content() {
    const options = [
      {
        name: i18n("user.desktop_notifications.push_level.none"),
        value: "none",
      },
      { name: i18n("user.desktop_notifications.push_level.all"), value: "all" },
    ];

    if (this.chatAvailable) {
      options.push({
        name: i18n("user.desktop_notifications.push_level.chat_only"),
        value: "chat_only",
      });
    }

    return options;
  }

  get value() {
    if (this.args.model.isCurrent && !this.desktopNotifications.isSubscribed) {
      return "none";
    }

    if (this.level === "chat_only" && !this.chatAvailable) {
      return "all";
    }

    return this.level;
  }

  @action
  async onChange(value) {
    if (!this.args.model.isCurrent) {
      await this.persistLevel(value);
      return;
    }

    if (value === "none") {
      if (await this.desktopNotifications.disable()) {
        await this.persistLevel("none");
      }
      return;
    }

    if (!this.desktopNotifications.isSubscribed) {
      try {
        await this.desktopNotifications.enable();
      } catch {
        // handled by the subscription check below
      }

      if (!this.desktopNotifications.isSubscribed) {
        this.level = "none";
        return;
      }
    }

    await this.persistLevel(value);
  }

  async persistLevel(value) {
    this.level = value;
    this.args.model.set("user_option.push_notification_level", value);
    await this.args.model
      .save(["push_notification_level"])
      .catch(popupAjaxError);
  }

  <template>
    {{#if (and @model.isCurrent this.desktopNotifications.isNotSupported)}}
      <DButton
        class="btn-default"
        @disabled="true"
        @icon="bell-slash"
        @label="user.desktop_notifications.not_supported"
      />
    {{else if
      (and @model.isCurrent this.desktopNotifications.isDeniedPermission)
    }}
      <DButton
        class="btn-default"
        @disabled="true"
        @icon="bell-slash"
        @label="user.desktop_notifications.perm_denied_btn"
      />
      <span>
        {{i18n "user.desktop_notifications.perm_denied_expl"}}
      </span>
    {{else}}
      <label class="sr-only" id="user-push-notification-level-label">{{i18n
          "user.desktop_notifications.push_level.title"
        }}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if this.siteSettings.enable_new_select_controls}}
        <DSelect
          class="push-notification-select"
          @ariaLabelledBy="user-push-notification-level-label"
          @clearMode="never"
          @onChange={{this.onChange}}
          @options={{this.content}}
          @value={{this.value}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          class="push-notification-select"
          @content={{this.content}}
          @onChange={{this.onChange}}
          @value={{this.value}}
          @valueProperty="value"
        />
      {{/if}}
    {{/if}}
  </template>
}
