import { fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import UserChooser from "discourse/select-kit/components/user-chooser";
import { i18n } from "discourse-i18n";
import BaseField from "./da-base-field.gjs";
import DAFieldDescription from "./da-field-description.gjs";
import DAFieldLabel from "./da-field-label.gjs";

export default class UserField extends BaseField {
  @action
  onChangeUsername(usernames, items) {
    this.mutValue(usernames?.[0], items);
  }

  @action
  modifyContent(field, content) {
    content = field.acceptedContexts
      .map((context) => {
        return {
          name: i18n(
            `discourse_automation.scriptables.${field.targetName}.fields.${field.name}.${context}_context`
          ),
          username: context,
        };
      })
      .concat(content);

    return content;
  }

  <template>
    <section class="field user-field">
      <div class="control-group">
        <DAFieldLabel @field={{@field}} @label={{@label}} />

        <div class="controls">
          <UserChooser
            @modifyContent={{fn this.modifyContent @field}}
            @onChange={{this.onChangeUsername}}
            @options={{hash
              maximum=1
              excludeCurrentUser=false
              disabled=@field.isDisabled
            }}
            @value={{@field.metadata.value}}
          />

          <DAFieldDescription @description={{@description}} />
        </div>
      </div>
    </section>
  </template>
}
