import Component from "@glimmer/component";
import { service } from "@ember/service";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";

export default class EmailLevelWhenAssigned extends Component {
  static shouldRender(args) {
    return args.model?.can_assign;
  }

  @service siteSettings;

  emailLevels = ["always", "different_users", "never"].map((value) => ({
    name: i18n(`user.email_level_when_assigned.${value}`),
    value,
  }));

  <template>
    <@outletArgs.form.Field
      @format="full"
      @name="email_level_when_assigned"
      @showOptional={{false}}
      @title={{i18n "user.email_level_when_assigned.label"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <DNativeSelect
          class="form-kit__control-select"
          id={{field.id}}
          @includeNone={{false}}
          @onChange={{field.set}}
          @value={{or field.value this.siteSettings.assign_mailer}}
          as |select|
        >
          {{#each this.emailLevels as |option|}}
            <select.Option
              @value={{option.value}}
            >{{option.name}}</select.Option>
          {{/each}}
        </DNativeSelect>
      </field.Control>
    </@outletArgs.form.Field>
  </template>
}
