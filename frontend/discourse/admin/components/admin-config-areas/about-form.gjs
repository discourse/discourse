import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

// The About page form, shared by /admin/config/about and the new admin
// navigation's About your site › General tab.
export default class AdminConfigAreasAboutForm extends Component {
  @service site;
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

  get orderings() {
    return this.#setting("about_page_extra_groups_order").choices;
  }

  @cached
  get formData() {
    const data = {
      name: this.#localizedValue("title"),
      summary: this.#localizedValue("site_description"),
      extendedDescription: this.#localizedValue("extended_site_description"),
    };

    if (!this.isDefaultLocale) {
      return data;
    }

    return {
      ...data,
      communityTitle: this.#value("short_site_description"),
      aboutBannerImage: this.#value("about_banner_image"),
      communityOwner: this.#value("community_owner"),
      contactEmail: this.#value("contact_email"),
      contactURL: this.#value("contact_url"),
      contactUsername: this.#value("site_contact_username") || null,
      contactGroupName:
        this.site.groupsById[this.#value("site_contact_group_name")]?.id ??
        null,
      companyName: this.#value("company_name"),
      companyURL: this.#value("company_url"),
      aboutPageExtraGroups: this.#value("about_page_extra_groups")
        .split("|")
        .filter(Boolean)
        .map(Number),
      aboutPageExtraGroupsInitialMembers: this.#value(
        "about_page_extra_groups_initial_members"
      ),
      aboutPageExtraGroupsOrder: this.#value("about_page_extra_groups_order"),
      aboutPageExtraGroupsShowDescription:
        this.#value("about_page_extra_groups_show_description") === "true",
    };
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

  #setting(name) {
    return this.args.data.find((value) => value.setting === name);
  }

  #value(name) {
    return this.#setting(name).value;
  }

  #localizedValue(name) {
    if (this.isDefaultLocale) {
      return this.#value(name);
    }

    return this.localizations?.[name]?.value ?? "";
  }

  #payload(data) {
    const generalSettings = {
      name: data.name,
      summary: data.summary,
      extended_description: data.extendedDescription,
    };

    if (!this.isDefaultLocale) {
      return { locale: this.selectedLocale, general_settings: generalSettings };
    }

    return {
      general_settings: {
        ...generalSettings,
        community_title: data.communityTitle,
        about_banner_image: data.aboutBannerImage,
      },
      contact_information: {
        community_owner: data.communityOwner,
        contact_email: data.contactEmail,
        contact_url: data.contactURL,
        contact_username: data.contactUsername,
        contact_group_name: data.contactGroupName,
      },
      your_organization: {
        company_name: data.companyName,
        company_url: data.companyURL,
      },
      extra_groups: {
        groups: data.aboutPageExtraGroups.join("|"),
        initial_members: data.aboutPageExtraGroupsInitialMembers,
        order: data.aboutPageExtraGroupsOrder,
        show_description: data.aboutPageExtraGroupsShowDescription,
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
                @collapsable={{true}}
                @heading="admin.config_areas.about.general_settings"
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
                  class="admin-config-area-about__contact-information-section"
                  @collapsable={{true}}
                  @heading="admin.config_areas.about.contact_information"
                >
                  <:content>
                    <AdminConfigAreasAboutContactInformation @form={{form}} />
                  </:content>
                </AdminConfigAreaCard>
                <AdminConfigAreaCard
                  class="admin-config-area-about__your-organization-section"
                  @collapsable={{true}}
                  @description="admin.config_areas.about.your_organization_description"
                  @heading="admin.config_areas.about.your_organization"
                >
                  <:content>
                    <AdminConfigAreasAboutYourOrganization @form={{form}} />
                  </:content>
                </AdminConfigAreaCard>
                <AdminConfigAreaCard
                  class="admin-config-area-about__extra-groups-section"
                  @collapsable={{true}}
                  @description="admin.config_areas.about.extra_groups.description"
                  @heading="admin.config_areas.about.extra_groups.heading"
                >
                  <:content>
                    <AdminConfigAreasAboutExtraGroups
                      @form={{form}}
                      @orderings={{this.orderings}}
                    />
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
