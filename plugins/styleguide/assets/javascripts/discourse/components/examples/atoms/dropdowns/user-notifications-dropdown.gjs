import Component from "@glimmer/component";
import { service } from "@ember/service";
import UserNotificationLevel from "discourse/components/user-notification-level";
import UserNotificationsDropdown from "discourse/select-kit/components/user-notifications-dropdown";

async function noop() {}

export default class UserNotificationsDropdownExample extends Component {
  @service currentUser;
  @service siteSettings;

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <UserNotificationLevel
        @updateNotificationLevel={{noop}}
        @user={{this.currentUser}}
      />
    {{else}}
      <UserNotificationsDropdown
        @user={{this.currentUser}}
        @value="changeToNormal"
      />
    {{/if}}
  </template>
}
