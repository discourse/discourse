import Component from "@glimmer/component";
import { action } from "@ember/object";
import { service } from "@ember/service";
import GroupChooser from "discourse/select-kit/components/group-chooser";
import UserChooser from "discourse/select-kit/components/user-chooser";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasAboutContactInformation extends Component {
  @service site;

  @action
  setContactUsername(usernames, { set }) {
    set("contactUsername", usernames[0] || null);
  }

  @action
  setContactGroup(groupIds, { set }) {
    set("contactGroupName", groupIds[0] ?? null);
  }

  <template>
    <@form.Field
      @description={{i18n "admin.config_areas.about.community_owner_help"}}
      @format="large"
      @name="communityOwner"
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
      @format="large"
      @name="contactEmail"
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
      @format="large"
      @name="contactURL"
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
      @format="large"
      @name="contactUsername"
      @onSet={{this.setContactUsername}}
      @title={{i18n "admin.config_areas.about.site_contact_name"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <UserChooser
          @onChange={{field.set}}
          @options={{hash maximum=1}}
          @value={{field.value}}
        />
      </field.Control>
    </@form.Field>

    <@form.Field
      @description={{i18n "admin.config_areas.about.site_contact_group_help"}}
      @format="large"
      @name="contactGroupName"
      @onSet={{this.setContactGroup}}
      @title={{i18n "admin.config_areas.about.site_contact_group"}}
      @type="custom"
      as |field|
    >
      <field.Control>
        <GroupChooser
          @content={{this.site.groups}}
          @onChange={{field.set}}
          @options={{hash maximum=1}}
          @value={{field.value}}
        />
      </field.Control>
    </@form.Field>
  </template>
}
