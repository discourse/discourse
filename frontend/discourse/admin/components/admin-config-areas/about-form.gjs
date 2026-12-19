import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import { fromWire } from "discourse/admin/components/admin-settings-form";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

const TRANSLATABLE = ["title", "site_description", "extended_site_description"];

// Today's About page form (/admin/config/about): its fields are named after
// the settings they edit, and one Update saves them all, or the selected
// language's translations.
export default class AdminConfigAreasAboutForm extends Component {
  @service siteSettings;
  @service toasts;

  @tracked saving = false;
  @tracked loadingLocalizations = false;
  @tracked selectedLocale = this.siteSettings.default_locale;
  @tracked localizations = {};

  get isDefaultLocale() {
    return this.selectedLocale === this.siteSettings.default_locale;
  }

  get contentLocalizationEnabled() {
    return this.siteSettings.content_localization_enabled;
  }

  get localeSelectorData() {
    return { locale: this.selectedLocale };
  }

  get localeSelectorHelpText() {
    if (this.isDefaultLocale) {
      return;
    }

    return i18n("admin.config_areas.about.locale_selector.description");
  }

  get availableLocales() {
    const supportedLocales = new Set([
      this.siteSettings.default_locale,
      ...(this.siteSettings.content_localization_supported_locales || "")
        .split("|")
        .filter(Boolean),
    ]);

    return this.siteSettings.available_locales.filter((locale) =>
      supportedLocales.has(locale.value)
    );
  }

  @cached
  get formData() {
    if (!this.isDefaultLocale) {
      return Object.fromEntries(
        TRANSLATABLE.map((name) => [
          name,
          this.localizations?.[name]?.value ?? "",
        ])
      );
    }
    return Object.fromEntries(
      this.args.data.map((setting) => [
        setting.setting,
        fromWire(setting, setting.value),
      ])
    );
  }

  @action
  async save(data) {
    this.saving = true;

    try {
      await ajax(
        this.isDefaultLocale
          ? "/admin/config/about.json"
          : "/admin/config/about/localizations.json",
        { type: "PUT", data: this.#payload(data) }
      );
      this.toasts.success({
        duration: "short",
        data: { message: i18n("admin.config_areas.about.toasts.saved") },
      });
    } catch (err) {
      popupAjaxError(err);
    } finally {
      this.saving = false;
    }
  }

  @action
  async updateLocale(locale) {
    this.selectedLocale = locale;

    if (this.isDefaultLocale) {
      this.localizations = {};
      this.loadingLocalizations = false;
      return;
    }

    this.loadingLocalizations = true;

    try {
      const response = await ajax("/admin/config/about/localizations.json", {
        data: { locale },
      });

      if (this.selectedLocale === locale) {
        this.localizations = response.localizations;
      }
    } catch (err) {
      popupAjaxError(err);
    } finally {
      if (this.selectedLocale === locale) {
        this.loadingLocalizations = false;
      }
    }
  }

  @action
  async updateLocaleField(name, locale) {
    if (name === "locale") {
      await this.updateLocale(locale);
    }
  }

  #payload(data) {
    const generalSettings = {
      name: data.title,
      summary: data.site_description,
      extended_description: data.extended_site_description,
    };

    if (!this.isDefaultLocale) {
      return { locale: this.selectedLocale, general_settings: generalSettings };
    }

    return {
      general_settings: {
        ...generalSettings,
        community_title: data.short_site_description,
        about_banner_image: data.about_banner_image,
      },
      contact_information: {
        community_owner: data.community_owner,
        contact_email: data.contact_email,
        contact_url: data.contact_url,
        contact_username: data.site_contact_username,
        contact_group_name: data.site_contact_group_name,
      },
      your_organization: {
        company_name: data.company_name,
        company_url: data.company_url,
      },
      extra_groups: {
        groups: data.about_page_extra_groups.join("|"),
        initial_members: data.about_page_extra_groups_initial_members,
        order: data.about_page_extra_groups_order,
        show_description: data.about_page_extra_groups_show_description,
      },
    };
  }

  <template>
    <div class="admin-container admin-config-page__main-area">
      <div class="admin-config-area">
        <div class="admin-config-area__primary-content">
          {{#if this.contentLocalizationEnabled}}
            <div class="admin-config-area-about__language-toolbar">
              <Form
                class="admin-config-area-about__locale-form"
                @data={{this.localeSelectorData}}
                @onSet={{this.updateLocaleField}}
                as |form|
              >
                <form.Field
                  class="admin-config-area-about__locale-selector"
                  @format="large"
                  @helpText={{this.localeSelectorHelpText}}
                  @name="locale"
                  @showOptional={{false}}
                  @title={{i18n
                    "admin.config_areas.about.locale_selector.title"
                  }}
                  @type="select"
                  as |field|
                >
                  <field.Control
                    class="admin-config-area-about__locale-selector-dropdown"
                    @includeNone={{false}}
                    as |select|
                  >
                    {{#each this.availableLocales as |locale|}}
                      <select.Option @value={{locale.value}}>
                        {{locale.name}}
                      </select.Option>
                    {{/each}}
                  </field.Control>
                </form.Field>
              </Form>
            </div>
          {{/if}}

          <DConditionalLoadingSpinner @condition={{this.loadingLocalizations}}>
            <Form
              class="admin-config-area-about__form"
              @data={{this.formData}}
              @onSubmit={{this.save}}
              as |form|
            >
              <AdminConfigAreaCard
                class="admin-config-area-about__general-settings-section"
                @heading="admin.config_areas.about.about_section"
              >
                <:content>
                  <AdminConfigAreasAboutGeneralSettings
                    @form={{form}}
                    @isDefaultLocale={{this.isDefaultLocale}}
                  />
                </:content>
              </AdminConfigAreaCard>
              {{#if this.isDefaultLocale}}
                <AdminConfigAreaCard
                  class="admin-config-area-about__extra-groups-section"
                  @description="admin.config_areas.about.team_description"
                  @heading="admin.config_areas.about.team"
                >
                  <:content>
                    <AdminConfigAreasAboutExtraGroups
                      @form={{form}}
                      @settings={{@data}}
                    />
                  </:content>
                </AdminConfigAreaCard>
                <AdminConfigAreaCard
                  class="admin-config-area-about__your-organization-section"
                  @description="admin.config_areas.about.your_organization_description"
                  @heading="admin.config_areas.about.your_organization"
                >
                  <:content>
                    <AdminConfigAreasAboutYourOrganization @form={{form}} />
                  </:content>
                </AdminConfigAreaCard>
                <AdminConfigAreaCard
                  class="admin-config-area-about__contact-information-section"
                  @heading="admin.config_areas.about.contact_information"
                >
                  <:content>
                    <AdminConfigAreasAboutContactInformation @form={{form}} />
                  </:content>
                </AdminConfigAreaCard>
              {{/if}}

              <form.Submit
                @disabled={{this.saving}}
                @label="admin.config_areas.about.update"
              />
            </Form>
          </DConditionalLoadingSpinner>
        </div>
      </div>
    </div>
  </template>
}
