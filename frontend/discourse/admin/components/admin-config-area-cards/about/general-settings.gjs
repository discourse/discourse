import Component from "@glimmer/component";
import { action } from "@ember/object";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasAboutGeneralSettings extends Component {
  @action
  setImage(upload, { set, name }) {
    set(name, upload?.url ?? null);
  }

  <template>
    <@form.Field
      @format="max"
      @name="title"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.community_name"}}
      @type="input"
      @validation={{if @isDefaultLocale "required"}}
      as |field|
    >
      <field.Control
        placeholder={{i18n
          "admin.config_areas.about.community_name_placeholder"
        }}
      />
    </@form.Field>

    <@form.Field
      @format="max"
      @name="site_description"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.community_summary"}}
      @type="input"
      as |field|
    >
      <field.Control />
    </@form.Field>

    <@form.Field
      @format="max"
      @name="extended_site_description"
      @showOptional={{false}}
      @title={{i18n "admin.config_areas.about.community_description"}}
      @type="composer"
      as |field|
    >
      <field.Control />
    </@form.Field>

    {{#if @isDefaultLocale}}
      <@form.Field
        @description={{i18n "admin.config_areas.about.community_title_help"}}
        @format="max"
        @name="short_site_description"
        @showOptional={{false}}
        @title={{i18n "admin.config_areas.about.community_title"}}
        @type="input"
        as |field|
      >
        <field.Control />
      </@form.Field>

      <@form.Field
        @format="max"
        @helpText={{i18n "admin.config_areas.about.banner_image_help"}}
        @name="about_banner_image"
        @onSet={{this.setImage}}
        @showOptional={{false}}
        @title={{i18n "admin.config_areas.about.banner_image"}}
        @type="image"
        as |field|
      >
        <field.Control @type="site_setting" />
      </@form.Field>
    {{/if}}
  </template>
}
