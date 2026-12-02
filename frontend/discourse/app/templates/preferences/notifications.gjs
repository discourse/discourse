import { fn } from "@ember/helper";
import PluginOutlet from "discourse/components/plugin-outlet";
import PreferenceCheckbox from "discourse/components/preference-checkbox";
import PushNotificationSelect from "discourse/components/push-notification-select";
import UserNotificationSchedule from "discourse/components/user-notification-schedule";
import lazyHash from "discourse/helpers/lazy-hash";
import ComboBox from "discourse/select-kit/components/combo-box";
import DSaveControls from "discourse/ui-kit/d-save-controls";
import DSelect from "discourse/ui-kit/select/d-select";
import { i18n } from "discourse-i18n";

export default <template>
  <div class="control-group notifications">
    <label class="control-label">{{i18n "user.notifications"}}</label>

    <div
      class="controls controls-dropdown"
      data-setting-name="user-like-notification-frequency"
    >
      <label id="user-like-notification-frequency-label">{{i18n
          "user.like_notification_frequency.title"
        }}</label>
      {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
      {{#if @controller.siteSettings.enable_new_select_controls}}
        <DSelect
          @ariaLabelledBy="user-like-notification-frequency-label"
          @clearMode="never"
          @onChange={{fn
            (mut @controller.model.user_option.like_notification_frequency)
          }}
          @options={{@controller.likeNotificationFrequencies}}
          @value={{@controller.model.user_option.like_notification_frequency}}
          @valueField="value"
          @variant="static"
        />
      {{else}}
        <ComboBox
          @content={{@controller.likeNotificationFrequencies}}
          @onChange={{fn
            (mut @controller.model.user_option.like_notification_frequency)
          }}
          @value={{@controller.model.user_option.like_notification_frequency}}
          @valueProperty="value"
        />
      {{/if}}
    </div>

    <PreferenceCheckbox
      class="pref-notify-on-linked-posts"
      data-setting-name="user-notify-on-linked-posts"
      @checked={{@controller.model.user_option.notify_on_linked_posts}}
      @labelKey="user.notify_on_linked_posts"
    />
  </div>

  {{#unless @controller.capabilities.isAppWebview}}
    <div
      class="control-group desktop-notifications"
      data-setting-name="user-desktop-notifications"
    >
      <label class="control-label">{{i18n
          "user.desktop_notifications.label"
        }}</label>
      <PushNotificationSelect @model={{@controller.model}} />
      <div class="instructions">{{i18n
          "user.desktop_notifications.each_browser_note"
        }}</div>
      <span>
        <PluginOutlet
          @connectorTagName="div"
          @name="user-preferences-desktop-notifications"
          @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
        />
      </span>
    </div>
  {{/unless}}

  {{#if @controller.model.admin}}
    <div class="control-group upcoming-changes">
      <label class="control-label">{{i18n
          "user.upcoming_changes.title"
        }}</label>

      <PreferenceCheckbox
        class="pref-enable-upcoming-change-available-notifications"
        data-setting-name="user-enable-upcoming-change-available-notifications"
        @checked={{@controller.model.user_option.enable_upcoming_change_available_notifications}}
        @labelKey="user.upcoming_changes.enable_available_notifications"
      />
    </div>
  {{/if}}

  <UserNotificationSchedule @model={{@controller.model}} />

  <span>
    <PluginOutlet
      @connectorTagName="div"
      @name="user-preferences-notifications"
      @outletArgs={{lazyHash model=@controller.model save=@controller.save}}
    />
  </span>

  <br />

  <span>
    <PluginOutlet
      @connectorTagName="div"
      @name="user-custom-controls"
      @outletArgs={{lazyHash model=@controller.model}}
    />
  </span>

  <DSaveControls
    @action={{@controller.save}}
    @model={{@controller.model}}
    @saved={{@controller.saved}}
  />
</template>
