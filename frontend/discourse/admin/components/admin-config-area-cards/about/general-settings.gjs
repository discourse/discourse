import Component from "@glimmer/component";
import { cached } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";

export default class AdminConfigAreasAboutGeneralSettings extends Component {
  @service toasts;

  @cached
  get data() {
    return {
      name: this.#settingValue("title", this.args.generalSettings.title),
      summary: this.#settingValue(
        "site_description",
        this.args.generalSettings.siteDescription
      ),
      extendedDescription: this.#settingValue(
        "extended_site_description",
        this.args.generalSettings.extendedSiteDescription
      ),
      communityTitle: this.args.generalSettings.communityTitle.value,
      aboutBannerImage: this.args.generalSettings.aboutBannerImage.value,
    };
  }

  get #savePath() {
    if (this.args.isDefaultLocale) {
      return "/admin/config/about.json";
    }

    return "/admin/config/about/localizations.json";
  }

  get nameValidation() {
    return this.args.isDefaultLocale ? "required" : null;
  }

  @action
  async save(data) {
    try {
      this.args.setGlobalSavingStatus(true);
      await ajax(this.#savePath, {
        type: "PUT",
        data: this.#saveData(data),
      });
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            "admin.config_areas.about.toasts.general_settings_saved"
          ),
        },
      });
    } catch (err) {
      popupAjaxError(err);
    } finally {
      this.args.setGlobalSavingStatus(false);
    }
  }

  @action
  setImage(upload, { set }) {
    set("aboutBannerImage", upload?.url ?? null);
  }

  @action
  setSettingImage(upload, { set, name }) {
    set(name, upload?.url ?? null);
  }

  #saveData(data) {
    const payload = {
      locale: this.args.locale,
      general_settings: {
        name: data.name,
        summary: data.summary,
        extended_description: data.extendedDescription,
      },
    };

    if (this.args.isDefaultLocale) {
      payload.general_settings.about_banner_image = data.aboutBannerImage;
      payload.general_settings.community_title = data.communityTitle;
    }

    return payload;
  }

  #settingValue(settingName, setting) {
    if (this.args.isDefaultLocale) {
      return setting.value;
    }

    return this.args.localizations?.[settingName]?.value ?? "";
  }

  <template>
    {{#if @form}}
      {{! Fields of the settings form that renders the card, named after the
          settings; that form saves them. }}
      <@form.Field
        @format="max"
        @name="title"
        @showOptional={{false}}
        @title={{i18n "admin.config_areas.about.community_name"}}
        @type="input"
        @validation={{this.nameValidation}}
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
          @onSet={{this.setSettingImage}}
          @showOptional={{false}}
          @title={{i18n "admin.config_areas.about.banner_image"}}
          @type="image"
          as |field|
        >
          <field.Control @type="site_setting" />
        </@form.Field>
      {{/if}}
    {{else}}
      <Form @data={{this.data}} @onSubmit={{this.save}} as |form|>
        <form.Field
          @format="large"
          @name="name"
          @title={{i18n "admin.config_areas.about.community_name"}}
          @type="input"
          @validation={{this.nameValidation}}
          as |field|
        >
          <field.Control
            placeholder={{i18n
              "admin.config_areas.about.community_name_placeholder"
            }}
          />
        </form.Field>

        <form.Field
          @format="large"
          @name="summary"
          @title={{i18n "admin.config_areas.about.community_summary"}}
          @type="input"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @name="extendedDescription"
          @title={{i18n "admin.config_areas.about.community_description"}}
          @type="composer"
          as |field|
        >
          <field.Control />
        </form.Field>

        {{#if @isDefaultLocale}}
          <form.Field
            @description={{i18n
              "admin.config_areas.about.community_title_help"
            }}
            @format="large"
            @name="communityTitle"
            @title={{i18n "admin.config_areas.about.community_title"}}
            @type="input"
            as |field|
          >
            <field.Control />
          </form.Field>
        {{/if}}

        {{#if @isDefaultLocale}}
          <form.Field
            @helpText={{i18n "admin.config_areas.about.banner_image_help"}}
            @name="aboutBannerImage"
            @onSet={{this.setImage}}
            @title={{i18n "admin.config_areas.about.banner_image"}}
            @type="image"
            as |field|
          >
            <field.Control @type="site_setting" />
          </form.Field>
        {{/if}}

        <form.Submit
          @disabled={{@globalSavingStatus}}
          @label="admin.config_areas.about.update"
        />
      </Form>
    {{/if}}
  </template>
}
