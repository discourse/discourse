import { computed } from "@ember/object";
import { classNames } from "@ember-decorators/component";
import deprecated from "discourse/lib/deprecated";
import { topicLevels } from "discourse/lib/notification-levels";
import NotificationsButtonComponent from "discourse/select-kit/components/notifications-button";
import {
  pluginApiIdentifiers,
  selectKitOptions,
} from "discourse/select-kit/components/select-kit";

@classNames("topic-notifications-options")
@selectKitOptions({
  i18nPrefix: "topic.notifications",
  i18nPostfix: "i18nPostfix",
  showCaret: true,
})
@pluginApiIdentifiers("topic-notifications-options")
export default class TopicNotificationsOptions extends NotificationsButtonComponent {
  content = topicLevels;

  init() {
    super.init(...arguments);

    deprecated(
      "discourse/select-kit/components/topic-notifications-options is deprecated and will be removed.",
      {
        id: "discourse.select-kit.unused-components",
        since: "2026.12.0",
      }
    );
  }

  @computed("topic.archetype")
  get i18nPostfix() {
    return this.topic.archetype === "private_message" ? "_pm" : "";
  }
}
