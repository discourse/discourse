import Component from "@glimmer/component";
import { cached, tracked } from "@glimmer/tracking";
import { untrack } from "@glimmer/validator";
import { action } from "@ember/object";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { scheduleOnce } from "@ember/runloop";
import { service } from "@ember/service";
import AdminConfigAreaCard from "discourse/admin/components/admin-config-area-card";
import AdminConfigAreasAboutContactInformation from "discourse/admin/components/admin-config-area-cards/about/contact-information";
import AdminConfigAreasAboutExtraGroups from "discourse/admin/components/admin-config-area-cards/about/extra-groups";
import AdminConfigAreasAboutGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/general-settings";
import AdminConfigAreasAboutYourOrganization from "discourse/admin/components/admin-config-area-cards/about/your-organization";
import AdminSiteSettingsChangesBanner from "discourse/admin/components/admin-site-settings-changes-banner";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import { i18n } from "discourse-i18n";

// Form fields and the site settings they edit.
const SETTINGS = {
  name: "title",
  summary: "site_description",
  extendedDescription: "extended_site_description",
  communityTitle: "short_site_description",
  aboutBannerImage: "about_banner_image",
  communityOwner: "community_owner",
  contactEmail: "contact_email",
  contactURL: "contact_url",
  contactUsername: "site_contact_username",
  contactGroupName: "site_contact_group_name",
  companyName: "company_name",
  companyURL: "company_url",
  aboutPageExtraGroups: "about_page_extra_groups",
  aboutPageExtraGroupsInitialMembers: "about_page_extra_groups_initial_members",
  aboutPageExtraGroupsOrder: "about_page_extra_groups_order",
  aboutPageExtraGroupsShowDescription:
    "about_page_extra_groups_show_description",
  aboutPageHiddenGroups: "about_page_hidden_groups",
};

// The form's cards, by id: About your site's Community tab shows "about" and
// "team", its Organization tab "organization" and "contact".
const ALL_CARDS = ["about", "team", "organization", "contact"];

// Left out of the change tracker while empty; the form shows they're required.
const REQUIRED = new Set([
  "name",
  "aboutPageExtraGroupsInitialMembers",
  "aboutPageExtraGroupsOrder",
]);

function toWire(field, value) {
  switch (field) {
    case "aboutPageExtraGroups":
    case "aboutPageHiddenGroups":
      return (value ?? []).join("|");
    case "aboutPageExtraGroupsShowDescription":
      return value ? "true" : "false";
    default:
      return value === null || value === undefined ? "" : String(value);
  }
}

// The About page form, shared by /admin/config/about and the new admin
// navigation's About your site › Community and Organization tabs (`@cards`
// picks the cards). With `@useChangeTracker` (and SiteSetting models as
// `@data`), edits in the default locale go through the site setting change
// tracker and its "Save N changes" banner instead of the form's own Update
// button.
export default class AdminConfigAreasAboutForm extends Component {
  @service site;
  @service siteSettingChangeTracker;
  @service siteSettings;
  @service toasts;

  @tracked saving = false;
  @tracked loadingLocalizations = false;
  @tracked selectedLocale = this.siteSettings.default_locale;
  @tracked localizations = {};

  formApi = null;

  get cards() {
    return new Set(this.args.cards ?? ALL_CARDS);
  }

  get showsAbout() {
    return this.cards.has("about");
  }

  get showsTeam() {
    return this.cards.has("team");
  }

  get showsOrganization() {
    return this.cards.has("organization");
  }

  get showsContact() {
    return this.cards.has("contact");
  }

  // Only the About card has translatable fields.
  get showsLocaleSelector() {
    return this.contentLocalizationEnabled && this.showsAbout;
  }

  get isDefaultLocale() {
    return this.selectedLocale === this.siteSettings.default_locale;
  }

  get tracksChanges() {
    return this.args.useChangeTracker && this.isDefaultLocale;
  }

  // Saving or discarding from the banner changes the drafts outside the form.
  get pendingValues() {
    return this.tracksChanges
      ? Object.values(SETTINGS).map((name) => this.#setting(name).pendingValue)
      : [];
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
    return this.#formValues();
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
  registerApi(api) {
    this.formApi = api;
  }

  @action
  trackChange(field, value) {
    if (!this.tracksChanges || !SETTINGS[field]) {
      return;
    }
    const wireValue = toWire(field, value);
    if (REQUIRED.has(field) && wireValue === "") {
      return;
    }
    const setting = this.#setting(SETTINGS[field]);
    setting.buffered.set("value", wireValue);
    if (setting.hasPendingChanges) {
      this.siteSettingChangeTracker.add(setting);
    } else {
      this.siteSettingChangeTracker.remove(setting);
    }
  }

  @action
  syncDrafts() {
    scheduleOnce("afterRender", this, this.applyDrafts);
  }

  applyDrafts() {
    if (!this.tracksChanges || !this.formApi) {
      return;
    }
    const drafts = this.#formValues();
    for (const field of Object.keys(SETTINGS)) {
      if (
        toWire(field, this.formApi.get(field)) !== toWire(field, drafts[field])
      ) {
        this.formApi.set(field, drafts[field]);
      }
    }
  }

  @action
  async updateLocaleField(name, locale) {
    if (name === "locale") {
      await this.updateLocale(locale);
    }
  }

  #formValues() {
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
      aboutPageHiddenGroups: (this.#value("about_page_hidden_groups") ?? "")
        .split("|")
        .filter(Boolean)
        .map(Number),
    };
  }

  #setting(name) {
    return this.args.data.find((value) => value.setting === name);
  }

  // A new `@data` rebuilds the form, so the form doesn't follow its own
  // drafts; `applyDrafts` brings in changes made from the banner.
  #value(name) {
    const setting = this.#setting(name);
    return this.args.useChangeTracker
      ? untrack(() => setting.pendingValue)
      : setting.value;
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
          {{#if this.showsLocaleSelector}}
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
              @onRegisterApi={{this.registerApi}}
              @onSet={{this.trackChange}}
              @onSubmit={{this.save}}
              @validateOn={{if this.tracksChanges "change"}}
              {{didUpdate this.syncDrafts this.pendingValues}}
              as |form|
            >
              {{#if this.showsAbout}}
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
              {{/if}}
              {{#if this.isDefaultLocale}}
                {{#if this.showsTeam}}
                  <AdminConfigAreaCard
                    class="admin-config-area-about__extra-groups-section"
                    @description="admin.config_areas.about.team_description"
                    @heading="admin.config_areas.about.team"
                  >
                    <:content>
                      <AdminConfigAreasAboutExtraGroups
                        @form={{form}}
                        @orderings={{this.orderings}}
                      />
                    </:content>
                  </AdminConfigAreaCard>
                {{/if}}
                {{#if this.showsOrganization}}
                  <AdminConfigAreaCard
                    class="admin-config-area-about__your-organization-section"
                    @description="admin.config_areas.about.your_organization_description"
                    @heading="admin.config_areas.about.your_organization"
                  >
                    <:content>
                      <AdminConfigAreasAboutYourOrganization @form={{form}} />
                    </:content>
                  </AdminConfigAreaCard>
                {{/if}}
                {{#if this.showsContact}}
                  <AdminConfigAreaCard
                    class="admin-config-area-about__contact-information-section"
                    @heading="admin.config_areas.about.contact_information"
                  >
                    <:content>
                      <AdminConfigAreasAboutContactInformation @form={{form}} />
                    </:content>
                  </AdminConfigAreaCard>
                {{/if}}
              {{/if}}

              {{#unless this.tracksChanges}}
                <form.Submit
                  @disabled={{this.saving}}
                  @label="admin.config_areas.about.update"
                />
              {{/unless}}
            </Form>
          </DConditionalLoadingSpinner>
          {{#if @useChangeTracker}}
            <AdminSiteSettingsChangesBanner />
          {{/if}}
        </div>
      </div>
    </div>
  </template>
}
