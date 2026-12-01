import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import NotificationOptionsComponent from "discourse/select-kit/components/notifications-button";
import {
  pluginApiIdentifiers,
  selectKitOptions,
} from "discourse/select-kit/components/select-kit";

@classNames("group-notifications-button")
@selectKitOptions({
  i18nPrefix: "groups.notifications",
})
@pluginApiIdentifiers("group-notifications-button")
export default class GroupNotificationsButton extends NotificationOptionsComponent {
  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/group-notifications-button is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }
}
