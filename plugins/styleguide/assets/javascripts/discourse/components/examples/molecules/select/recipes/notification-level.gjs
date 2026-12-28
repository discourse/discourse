import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { allLevels } from "discourse/lib/notification-levels";
import DSelectNotificationLevel from "discourse/ui-kit/select/recipes/notification-levels/d-select-notification-level";
import { i18n } from "discourse-i18n";

const LEVELS = allLevels.map((level) => ({
  id: level.id,
  name: i18n(`topic.notifications.${level.key}.title`),
  icon: level.icon,
  description: i18n(`topic.notifications.${level.key}.description`),
}));

export default class NotificationLevelRecipeExample extends Component {
  @tracked value = 1;

  @action
  change(value) {
    this.value = value;
  }

  <template>
    <DSelectNotificationLevel
      @onChange={{this.change}}
      @options={{LEVELS}}
      @value={{this.value}}
    />
  </template>
}
