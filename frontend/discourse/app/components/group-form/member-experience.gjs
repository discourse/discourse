import Component from "@glimmer/component";
import { action } from "@ember/object";
import GroupFormFlair from "discourse/components/group-form/flair";
import NotificationsTracking from "discourse/components/notifications-tracking";
import { i18n } from "discourse-i18n";

const TRUST_LEVELS = [1, 2, 3, 4];

export default class GroupFormMemberExperience extends Component {
  trustLevels = TRUST_LEVELS;

  @action
  setTrustLevel(value, { set, name }) {
    return set(name, Number(value));
  }

  <template>
    <@form.Section ...attributes>
      <@form.CheckboxGroup as |group|>
        <group.Field
          @name="primary_group"
          @title={{i18n "admin.groups.manage.membership.primary_group"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </group.Field>

        <group.Field
          @name="publish_read_state"
          @title={{i18n "groups.form.publish_read_state"}}
          @type="checkbox"
          as |field|
        >
          <field.Control />
        </group.Field>
      </@form.CheckboxGroup>

      <@form.Field
        @format="large"
        @name="grant_trust_level"
        @onSet={{this.setTrustLevel}}
        @showOptional={{false}}
        @title={{i18n "groups.form.trust_level"}}
        @type="select"
        as |field|
      >
        <field.Control @includeNone={{false}} as |select|>
          <select.Option @value={{0}}>
            {{i18n "admin.groups.manage.membership.trust_levels_none"}}
          </select.Option>
          {{#each this.trustLevels as |level|}}
            <select.Option @value={{level}}>{{level}}</select.Option>
          {{/each}}
        </field.Control>
      </@form.Field>

      <@form.Field
        @format="large"
        @helpText={{i18n "groups.form.default_title_description"}}
        @name="title"
        @showOptional={{false}}
        @title={{i18n "admin.groups.default_title"}}
        @type="input"
        as |field|
      >
        <field.Control />
      </@form.Field>

      <@form.Field
        @format="large"
        @name="default_notification_level"
        @showOptional={{false}}
        @title={{i18n "groups.notification_level"}}
        @type="custom"
        as |field|
      >
        <field.Control>
          <NotificationsTracking
            class="group-form__notification-level"
            @levelId={{field.value}}
            @onChange={{field.set}}
            @prefix="groups.notifications"
          />
        </field.Control>
      </@form.Field>

      <@form.Section @title={{i18n "groups.form.flair.title"}}>
        <GroupFormFlair @form={{@form}} @transientData={{@transientData}} />
      </@form.Section>
    </@form.Section>
  </template>
}
