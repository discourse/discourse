import { hash } from "@ember/helper";
import CategoryNotificationsTracking from "discourse/components/category-notifications-tracking";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class CategoryNotificationLevelField extends BaseField {
  <template>
    <section class="field category-notification-level-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          <CategoryNotificationsTracking
            @levelId={{@field.metadata.value}}
            @onChange={{this.mutValue}}
            @texts={{hash ariaLabel=@label}}
          />

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>
}
