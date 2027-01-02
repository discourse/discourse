import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import legacyPickOne from "discourse/lib/legacy-pick-one";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import UserChooser from "discourse/select-kit/components/user-chooser";
import DSelectGroup from "discourse/ui-kit/select/recipes/groups/d-select-group";
import DSelectUser from "discourse/ui-kit/select/recipes/users/d-select-user";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasAboutContactInformation extends Component {
  @service site;
  @service siteSettings;

  @action
  setContactUsername(usernames, { set, name }) {
    set(name, usernames[0] || null);
  }

  @action
  setContactGroup(groupIds, { set, name }) {
    set(name, groupIds[0] ?? null);
  }

  <template>
    <@form.Field
      @description={{i18n "admin.config_areas.about.community_owner_help"}}
      @format="max"
      @name="community_owner"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.community_owner"}}
      @type="input"
      as |field|
    >
      <field.Control
        placeholder={{i18n
          "admin.config_areas.about.community_owner_placeholder"
        }}
      />
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.contact_email_help"}}
      @format="max"
      @name="contact_email"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.contact_email"}}
      @type="input-email"
      as |field|
    >
      <field.Control
        placeholder={{i18n
          "admin.config_areas.about.contact_email_placeholder"
        }}
      />
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.contact_url_help"}}
      @format="max"
      @name="contact_url"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.contact_url"}}
      @type="input-url"
      as |field|
    >
      <field.Control
        placeholder={{i18n "admin.config_areas.about.contact_url_placeholder"}}
      />
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.site_contact_name_help"}}
      @format="max"
      @name="site_contact_username"
      @onSet={{this.setContactUsername}}
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.site_contact_name"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectUser
            @clearMode="button"
            @describedBy={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @invalid={{if field.error true false}}
            @onChange={{legacyPickOne field.set}}
            @texts={{hash ariaLabel=field.title}}
            @value={{field.value}}
          />
        {{else}}
          <UserChooser
            @onChange={{field.set}}
            @options={{hash maximum=1}}
            @value={{field.value}}
          />
        {{/if}}
      </field.Control>
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.site_contact_group_help"}}
      @format="max"
      @name="site_contact_group_name"
      @onSet={{this.setContactGroup}}
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.site_contact_group"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectGroup
            @clearMode="button"
            @describedBy={{field.describedBy}}
            @disabled={{field.disabled}}
            @id={{field.id}}
            @invalid={{if field.error true false}}
            @onChange={{legacyPickOne field.set}}
            @texts={{hash ariaLabel=field.title}}
            @value={{field.value}}
          />
        {{else}}
          <GroupChooser
            @content={{this.site.groups}}
            @onChange={{field.set}}
            @options={{hash maximum=1}}
            @value={{field.value}}
          />
        {{/if}}
      </field.Control>
    </@form.Field>
  </template>
}
