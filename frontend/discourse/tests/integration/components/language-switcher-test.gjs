import {
  findAll,
  focus,
  render,
  triggerEvent,
  triggerKeyEvent,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import LanguageSwitcher from "discourse/components/language-switcher";
import { LOCALE_COOKIE } from "discourse/lib/content-localization";
import cookie, { removeCookie } from "discourse/lib/cookie";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import I18n, { i18n } from "discourse-i18n";

const SELECTOR = ".language-switcher-trigger";

/** The trigger's text as assistive technology gets it, without the parts hidden from it. */
function spokenText(selector) {
  const copy = document.querySelector(selector).cloneNode(true);
  copy
    .querySelectorAll("[aria-hidden='true']")
    .forEach((node) => node.remove());
  return copy.textContent.replace(/\s+/g, " ").trim();
}

/** Records the locales saved to the signed-in test user's account. */
function recordSavedLocales() {
  const saved = [];
  pretender.put("/u/eviltrout.json", (request) => {
    saved.push(new URLSearchParams(request.requestBody).get("locale"));
    return response({ user: {} });
  });
  return saved;
}

module("Integration | Component | <LanguageSwitcher />", function (hooks) {
  setupRenderingTest(hooks);

  async function open() {
    await triggerEvent(".fk-d-menu__trigger", "click");
  }

  hooks.beforeEach(function () {
    this.siteSettings.available_content_localization_locales = [
      { value: "en" },
      { value: "fr" },
      { value: "de" },
    ];

    this.siteSettings.available_locales = [
      { value: "en", name: "English" },
      { value: "fr", name: "Français (French)" },
      { value: "de", name: "Deutsch (German)" },
    ];
  });

  test("renders the current language code", async function (assert) {
    await render(<template><LanguageSwitcher /></template>);

    assert
      .dom(".language-switcher__locale")
      .hasText(I18n.locale.split("_")[0].toUpperCase());
  });

  test("opens menu with available locales", async function (assert) {
    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert.dom("[data-menu-option-id='en']").exists();
    assert.dom("[data-menu-option-id='fr']").exists();
    assert.dom("[data-menu-option-id='de']").exists();
  });

  test("keeps the saved language selected while filtering new choices", async function (assert) {
    this.siteSettings.allowed_user_locales = "fr";
    this.siteSettings.default_locale = "en";
    this.siteSettings.available_content_localization_locales.push({
      value: "ja",
    });
    const previousLocale = I18n.locale;
    I18n.locale = "de";

    try {
      await render(<template><LanguageSwitcher /></template>);
      await open();

      assert.dom("[data-menu-option-id='de']").hasClass("--selected");
      assert.dom("[data-menu-option-id='fr']").exists();
      assert.dom("[data-menu-option-id='ja']").doesNotExist();
    } finally {
      I18n.locale = previousLocale;
    }
  });

  test("displays locale names from language lookup service", async function (assert) {
    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert.dom("[data-menu-option-id='en'] .btn").hasText("English");
    assert.dom("[data-menu-option-id='fr'] .btn").hasText("Français (French)");
  });

  test("marks current locale as selected", async function (assert) {
    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert.dom(`[data-menu-option-id='${I18n.locale}']`).hasClass("--selected");
  });

  test("normalizes en_GB when en is not available", async function (assert) {
    this.siteSettings.available_content_localization_locales = [
      { value: "en_GB" },
      { value: "fr" },
    ];

    this.siteSettings.available_locales = [
      { value: "en_GB", name: "English (UK)" },
      { value: "fr", name: "Français (French)" },
    ];

    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert.dom("[data-menu-option-id='en_GB'] .btn").hasText("English");
  });

  test("does not normalize en_GB when en is also available", async function (assert) {
    this.siteSettings.available_content_localization_locales = [
      { value: "en" },
      { value: "en_GB" },
    ];

    this.siteSettings.available_locales = [
      { value: "en", name: "English" },
      { value: "en_GB", name: "English (UK)" },
    ];

    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert.dom("[data-menu-option-id='en_GB'] .btn").hasText("English (UK)");
  });

  test("normalizes pt_BR when pt is not available", async function (assert) {
    this.siteSettings.available_content_localization_locales = [
      { value: "pt_BR" },
      { value: "en" },
    ];

    this.siteSettings.available_locales = [
      { value: "pt_BR", name: "Portuguese (Português (BR))" },
      { value: "en", name: "English" },
    ];

    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert
      .dom("[data-menu-option-id='pt_BR'] .btn")
      .hasText("Portuguese (Português)");
  });

  test("does not normalize pt_BR when pt is also available", async function (assert) {
    this.siteSettings.available_content_localization_locales = [
      { value: "pt" },
      { value: "pt_BR" },
    ];

    this.siteSettings.available_locales = [
      { value: "pt", name: "Português" },
      { value: "pt_BR", name: "Português (Português (BR))" },
    ];

    await render(<template><LanguageSwitcher /></template>);
    await open();

    assert
      .dom("[data-menu-option-id='pt_BR'] .btn")
      .hasText("Português (Português (BR))");
  });

  module("with new select controls", function (flagHooks) {
    flagHooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
    });

    test("shows the current language's code and says its full name", async function (assert) {
      await render(<template><LanguageSwitcher /></template>);

      assert.dSelect(SELECTOR).hasValue("en");
      assert
        .dom(SELECTOR)
        .hasAttribute("role", "combobox")
        .hasAria("label", i18n("language_switcher.label"))
        .hasAttribute("title", i18n("language_switcher.title"));
      assert.dom(`${SELECTOR} .language-switcher__locale`).hasText("EN");
      assert.strictEqual(spokenText(SELECTOR), "English");
      assert.dom(`${SELECTOR} .d-select__caret`).exists();
    });

    test("lists the languages by name and checks the current one", async function (assert) {
      await render(<template><LanguageSwitcher /></template>);
      await dSelect(SELECTOR).open();

      assert.dSelect(SELECTOR).hasOptions(["en", "fr", "de"]);
      assert.deepEqual(
        findAll("[role='option']").map((row) => row.dataset.name),
        ["English", "Français (French)", "Deutsch (German)"]
      );
      assert.dSelect(SELECTOR).hasSelectedOption("en");
      assert
        .dom("[role='option'][data-value='en'] .d-select__option-selected-icon")
        .exists();
    });

    test("saves the picked language to the user's account", async function (assert) {
      const saved = recordSavedLocales();

      await render(<template><LanguageSwitcher /></template>);
      await dSelect(SELECTOR).select("fr");

      assert.deepEqual(saved, ["fr"]);
      assert.strictEqual(this.currentUser.locale, "fr");
    });

    test("saves nothing when Backspace is pressed on it", async function (assert) {
      const saved = recordSavedLocales();

      await render(<template><LanguageSwitcher /></template>);
      await focus(SELECTOR);
      await triggerKeyEvent(SELECTOR, "keydown", "Backspace");

      assert.deepEqual(saved, []);
      assert.strictEqual(this.currentUser.locale, undefined);
      assert.dSelect(SELECTOR).hasValue("en");
    });
  });
});

module(
  "Integration | Component | <LanguageSwitcher /> | signed out",
  function (hooks) {
    setupRenderingTest(hooks, { anonymous: true });

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.available_content_localization_locales = [
        { value: "en" },
        { value: "fr" },
      ];
      this.siteSettings.available_locales = [
        { value: "en", name: "English" },
        { value: "fr", name: "Français (French)" },
      ];
      removeCookie(LOCALE_COOKIE, { path: "/" });
    });

    hooks.afterEach(function () {
      removeCookie(LOCALE_COOKIE, { path: "/" });
    });

    test("remembers the picked language in a cookie", async function (assert) {
      await render(<template><LanguageSwitcher /></template>);
      await dSelect(SELECTOR).select("fr");

      assert.strictEqual(cookie(LOCALE_COOKIE), "fr");
    });
  }
);
