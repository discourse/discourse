import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { service } from "@ember/service";
import AdminConfigAreasAboutGeneralSettings from "discourse/admin/components/admin-config-area-cards/about/general-settings";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DConditionalLoadingSpinner from "discourse/ui-kit/d-conditional-loading-spinner";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import DSelectLocale from "discourse/ui-kit/select/recipes/locales/d-select-locale";
import { i18n } from "discourse-i18n";

const LOCALIZATIONS_URL = "/admin/config/about/localizations.json";
const TRANSLATABLE = ["title", "site_description", "extended_site_description"];

// Translations aren't site settings: their fields live under
// `about_translation`, which the settings form leaves alone, and save with
// their own button.
const TRANSLATION = "about_translation";

/**
 * The About general settings card in a settings form (`@form`, `@data`).
 * With content localization on, a language picker switches the translatable
 * fields to another language's translations.
 */
export default class AdminConfigAreasAboutTranslatableGeneralSettings extends Component {
  @service siteSettings;
  @service toasts;

  @tracked loading = false;
  @tracked saving = false;
  @tracked selectedLocale = this.siteSettings.default_locale;

  get availableLocales() {
    const supported = new Set([
      this.siteSettings.default_locale,
      ...(this.siteSettings.content_localization_supported_locales || "")
        .split("|")
        .filter(Boolean),
    ]);
    return this.siteSettings.available_locales.filter((locale) =>
      supported.has(locale.value)
    );
  }

  get isDefaultLocale() {
    return this.selectedLocale === this.siteSettings.default_locale;
  }

  get localeHelpText() {
    if (!this.isDefaultLocale) {
      return i18n("admin.config_areas.about.locale_selector.description");
    }
  }

  @action
  async saveTranslation() {
    const translation = this.args.data[TRANSLATION];
    this.saving = true;
    try {
      await ajax(LOCALIZATIONS_URL, {
        type: "PUT",
        data: {
          locale: this.selectedLocale,
          general_settings: {
            name: translation.title,
            summary: translation.site_description,
            extended_description: translation.extended_site_description,
          },
        },
      });
      this.toasts.success({
        duration: "short",
        data: {
          message: i18n(
            "admin.config_areas.about.toasts.general_settings_saved"
          ),
        },
      });
    } catch (error) {
      popupAjaxError(error);
    } finally {
      this.saving = false;
    }
  }

  @action
  async selectLocale(locale) {
    this.selectedLocale = locale;
    if (this.isDefaultLocale) {
      return;
    }

    this.loading = true;
    let localizations = {};
    try {
      ({ localizations } = await ajax(LOCALIZATIONS_URL, { data: { locale } }));
    } catch (error) {
      popupAjaxError(error);
    }
    if (this.selectedLocale === locale) {
      await this.args.form.set(
        TRANSLATION,
        Object.fromEntries(
          TRANSLATABLE.map((name) => [name, localizations?.[name]?.value ?? ""])
        )
      );
      this.loading = false;
    }
  }

  <template>
    {{#if this.siteSettings.content_localization_enabled}}
      <@form.Container
        class="admin-config-area-about__locale-selector"
        @format="large"
        @subtitle={{this.localeHelpText}}
        @title={{i18n "admin.config_areas.about.locale_selector.title"}}
      >
        {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
        {{#if this.siteSettings.enable_new_select_controls}}
          <DSelectLocale
            class="admin-config-area-about__locale-selector-dropdown"
            @clearMode="never"
            @locales={{this.availableLocales}}
            @onChange={{this.selectLocale}}
            @texts={{hash
              ariaLabel=(i18n "admin.config_areas.about.locale_selector.title")
            }}
            @value={{this.selectedLocale}}
          />
        {{else}}
          <DNativeSelect
            class="admin-config-area-about__locale-selector-dropdown"
            @includeNone={{false}}
            @onChange={{this.selectLocale}}
            @value={{this.selectedLocale}}
            as |select|
          >
            {{#each this.availableLocales as |locale|}}
              <select.Option
                @value={{locale.value}}
              >{{locale.name}}</select.Option>
            {{/each}}
          </DNativeSelect>
        {{/if}}
      </@form.Container>
    {{/if}}

    {{#if this.isDefaultLocale}}
      <AdminConfigAreasAboutGeneralSettings
        @form={{@form}}
        @isDefaultLocale={{true}}
      />
    {{else if this.loading}}
      <DConditionalLoadingSpinner @condition={{true}} />
    {{else}}
      <@form.Object @name={{TRANSLATION}} as |translation|>
        <AdminConfigAreasAboutGeneralSettings
          @form={{translation}}
          @isDefaultLocale={{false}}
        />
      </@form.Object>
      <@form.Actions>
        <DButton
          class="btn-primary admin-config-area-about__save-translation"
          @action={{this.saveTranslation}}
          @disabled={{this.saving}}
          @label="admin.config_areas.about.update"
        />
      </@form.Actions>
    {{/if}}
  </template>
}
