import Component from "@glimmer/component";
import { service } from "@ember/service";
import ComboBox from "discourse/select-kit/components/combo-box";
import { i18n } from "discourse-i18n";

export default class EmailLevelWhenAssigned extends Component {
  static shouldRender(args) {
    return args.model?.can_assign;
  }

  @service siteSettings;

  emailLevels = ["always", "different_users", "never"].map((value) => ({
    name: i18n(`discourse_assign.assign_mailer.${value}`),
    value,
  }));

  <template>
    <div
      class="controls controls-dropdown"
      data-setting-name="user-email-level-when-assigned"
    >
      <label for="user-email-level-when-assigned">{{i18n
          "user.email_level_when_assigned.label"
        }}</label>
      <ComboBox
        @content={{this.emailLevels}}
        @id="user-email-level-when-assigned"
        @onChange={{fn
          (mut @outletArgs.model.user_option.email_level_when_assigned)
        }}
        @value={{or
          @outletArgs.model.user_option.email_level_when_assigned
          this.siteSettings.assign_mailer
        }}
        @valueProperty="value"
      />
    </div>
  </template>
}
