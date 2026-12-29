import Service, { service } from "@ember/service";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";

@disableImplicitInjections
export default class LanguageNameLookup extends Service {
  @service siteSettings;

  /**
   * The site's record for a locale. A locale the site doesn't know, such as one it once translated
   * to, is named by its code.
   *
   * @param {string} locale
   * @returns {{ value: string, name: string, localized_name: string, native_name: string }}
   */
  findLocale(locale) {
    return (
      this.siteSettings.available_locales.find(
        ({ value }) => value === locale
      ) ?? {
        value: locale,
        name: locale,
        localized_name: locale,
        native_name: locale,
      }
    );
  }

  getLanguageName(locale) {
    return this.findLocale(locale).name || locale;
  }
}
