import { hash } from "@ember/helper";
import { action } from "@ember/object";
import { isBlank } from "@ember/utils";
import UserChooser from "discourse/select-kit/components/user-chooser";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class UsersField extends BaseField {
  @action
  onChangeUsers(users, items) {
    if (isBlank(users)) {
      users = undefined;
    }

    this.mutValue(users, items);
  }

  <template>
    <section class="field users-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          <UserChooser
            @onChange={{this.onChangeUsers}}
            @options={{hash
              excludeCurrentUser=false
              disabled=@field.isDisabled
              allowEmails=true
            }}
            @value={{@field.metadata.value}}
          />

          {{#if @field.metadata.allowsAutomation}}
            <span class="help-inline error">{{@field.metadata.error}}</span>
          {{/if}}

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>
}
