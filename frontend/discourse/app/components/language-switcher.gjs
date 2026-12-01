import Component from "@glimmer/component";
import { fn, hash } from "@ember/helper";
import { action } from "@ember/object";
import { service } from "@ember/service";
import DMenu from "discourse/float-kit/components/d-menu";
import { reload } from "discourse/helpers/page-reloader";
import { ajax } from "discourse/lib/ajax";
import {
  interfaceLanguageOptions,
  LOCALE_COOKIE,
  LOCALE_COOKIE_EXPIRY,
} from "discourse/lib/content-localization";
import cookie from "discourse/lib/cookie";
import getURL from "discourse/lib/get-url";
import DButton from "discourse/ui-kit/d-button";
import DDropdownMenu from "discourse/ui-kit/d-dropdown-menu";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import DSelect from "discourse/ui-kit/select/d-select";
import I18n, { i18n } from "discourse-i18n";

export default class LanguageSwitcher extends Component {
  @service siteSettings;
  @service languageNameLookup;
  @service currentUser;

  /** @returns {string | null} */
  get currentLocale() {
    return I18n.locale;
  }

  get currentLanguageCode() {
    return this.currentLocale.split("_")[0].toUpperCase();
  }

  get content() {
    const langs = interfaceLanguageOptions(
      this.siteSettings,
      this.siteSettings.available_content_localization_locales,
      this.currentUser ? this.currentLocale : undefined
    ).map(({ value }) => ({
      name: this.languageNameLookup.getLanguageName(value),
      value,
      isActive: value === this.currentLocale,
    }));

    // Cleanup "English" name when `en_GB` is the only English variant
    if (!langs.some(({ value }) => value === "en")) {
      const ukLang = langs.find((lang) => lang.value === "en_GB");
      if (ukLang) {
        ukLang.name = this.normalizeUKEnglish(ukLang.name);
      }
    }

    // Cleanup "Português" name when `pt_BR` is the only variant
    if (!langs.some(({ value }) => value === "pt")) {
      const ptbrName = langs.find((lang) => lang.value === "pt_BR");
      if (ptbrName) {
        ptbrName.name = this.normalizeBRPortuguese(ptbrName.name);
      }
    }

    return langs;
  }

  @action
  async changeLocale(locale) {
    await this.#saveLocale(locale);

    this.dMenu.close();
    // content should switch immediately,
    // but we need a hard refresh here for controls to switch to the new locale
    window.location.reload();
  }

  @action
  async pickLocale(locale) {
    await this.#saveLocale(locale);
    reload();
  }

  normalizeUKEnglish(text) {
    // strip all variants of "English (region)"
    let result = text.replace("(English (UK))", "");
    result = result
      .replace(/\s*\([^)]*\)/g, "")
      .replace(/\s+/g, " ")
      .trim();

    // Add back "(English)"
    if (text.includes("English") && !result.match(/^English/i)) {
      result += " (English)";
    }

    return result;
  }

  normalizeBRPortuguese(text) {
    let result = text.replace("(Português (BR))", "");
    result = result
      .replace(/\s*\([^)]*\)/g, "")
      .replace(/\s+/g, " ")
      .trim();

    // Add back "(Português)"
    if (text.includes("Português") && !result.match(/^Português/i)) {
      result += " (Português)";
    }

    return result;
  }

  @action
  onRegisterApi(api) {
    this.dMenu = api;
  }

  async #saveLocale(locale) {
    if (this.currentUser) {
      this.currentUser.set("locale", locale);
      await ajax(`/u/${this.currentUser.username}.json`, {
        type: "PUT",
        data: { locale },
      });
    } else {
      cookie(LOCALE_COOKIE, locale, {
        path: getURL("/"),
        expires: LOCALE_COOKIE_EXPIRY,
      });
    }
  }

  <template>
    {{! TODO (select-kit-replacement-cleanup): Remove the legacy branch after rollout. }}
    {{#if this.siteSettings.enable_new_select_controls}}
      <DSelect
        class="btn-flat"
        title={{i18n "language_switcher.title"}}
        @clearMode="never"
        @identifier="language-switcher"
        @onChange={{this.pickLocale}}
        @options={{this.content}}
        @selectedIcon="check"
        @texts={{hash ariaLabel=(i18n "language_switcher.label")}}
        @value={{this.currentLocale}}
        @valueField="value"
        @variant="static"
      >
        <:selection as |option|>
          {{! The trigger's text is read as its value, so it says the name the code stands for. }}
          <span aria-hidden="true" class="language-switcher__locale">
            {{~this.currentLanguageCode~}}
          </span>
          <span class="sr-only">{{option.record.name}}</span>
        </:selection>
      </DSelect>
    {{else}}
      <DMenu
        class="btn-flat"
        @identifier="language-switcher"
        @onRegisterApi={{this.onRegisterApi}}
        @title={{i18n "language_switcher.title"}}
      >
        <:trigger>
          <span class="language-switcher__locale">
            {{this.currentLanguageCode}}
          </span>
          {{dIcon "angle-down"}}
        </:trigger>
        <:content>
          <DDropdownMenu as |dropdown|>
            {{#each this.content as |option|}}
              <dropdown.item
                class="locale-options {{if option.isActive '--selected'}}"
                data-menu-option-id={{option.value}}
              >
                <DButton
                  @action={{fn this.changeLocale option.value}}
                  @translatedLabel={{option.name}}
                />
              </dropdown.item>
            {{/each}}
          </DDropdownMenu>
        </:content>
      </DMenu>
    {{/if}}
  </template>
}
