import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import UserNotificationLevel from "discourse/components/user-notification-level";
import UserNotificationsDropdownControl from "discourse/select-kit/components/user-notifications-dropdown";
import StyleguideSelectPair from "../../../../styleguide-select-pair.gjs";
import { comparisonControl } from "./support.js";

const UserNotificationsDropdown = comparisonControl(
  UserNotificationsDropdownControl
);

export default class UserNotificationsDropdownPair extends Component {
  @tracked legacyLevel = "normal";
  @tracked level = "normal";

  /** A stand-in user: ignoring needs a real account, so it isn't offered here. */
  user = { username: "sample", can_mute_user: true, can_ignore_user: false };

  /** Both controls save through these callbacks, which here only keep the level. */
  @action
  update({ level }) {
    this.level = level;
    return Promise.resolve();
  }

  @action
  updateLegacy({ level }) {
    this.legacyLevel = level;
    return Promise.resolve();
  }

  <template>
    <StyleguideSelectPair
      @legacyName="UserNotificationsDropdown"
      @legacyValue={{this.legacyLevel}}
      @name="UserNotificationLevel"
      @value={{this.level}}
    >
      <:legacy>
        <UserNotificationsDropdown
          @updateNotificationLevel={{this.updateLegacy}}
          @user={{this.user}}
        />
      </:legacy>
      <:current>
        <UserNotificationLevel
          @updateNotificationLevel={{this.update}}
          @user={{this.user}}
        />
      </:current>
    </StyleguideSelectPair>
  </template>
}
