import { find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ContentLanguagePreferences from "discourse/components/modal/content-language-preferences";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import formKit from "discourse/tests/helpers/form-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";

const ALL_LOCALES = [
  { name: "English", value: "en" },
  { name: "Español", value: "es" },
  { name: "Français", value: "fr" },
  { name: "日本語", value: "ja" },
];

const CONFIGURED_LOCALES = [
  { name: "English", value: "en" },
  { name: "Español", value: "es" },
];

module(
  "Integration | Component | Modal | content-language-preferences",
  function (hooks) {
    // The interface language field is only editable by anonymous visitors when something
    // honours the `locale` cookie, so these cases have to run without a current user.
    setupRenderingTest(hooks, { anonymous: true });

    hooks.beforeEach(function () {
      this.siteSettings.available_locales = ALL_LOCALES;
      this.siteSettings.available_content_localization_locales =
        CONFIGURED_LOCALES;
      this.siteSettings.allowed_user_locales = "all";
    });

    const noop = () => {};

    test("limits interface choices without changing installed languages", async function (assert) {
      this.siteSettings.allowed_user_locales = "ja";
      this.siteSettings.default_locale = "en";
      this.siteSettings.set_locale_from_cookie = true;

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert
        .dom(".content-language-preferences-modal select option")
        .exists({ count: 2 });
      assert
        .dom('.content-language-preferences-modal option[value="ja"]')
        .exists();
      assert
        .dom('.content-language-preferences-modal option[value="en"]')
        .exists();
      assert.deepEqual(this.siteSettings.available_locales, ALL_LOCALES);
    });

    test("anonymous visitors only get the locales the switcher honours", async function (assert) {
      this.siteSettings.set_locale_from_cookie = false;
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.content_localization_supported_locales = "es";
      this.siteSettings.content_localization_language_switcher = "all";

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert
        .dom(".content-language-preferences-modal select")
        .exists({ count: 1 });
      assert
        .dom(".content-language-preferences-modal select option")
        .exists(
          { count: 2 },
          "only the configured locales are offered, since the server discards the rest"
        );
      assert.dom(".content-language-preferences-modal select").isNotDisabled();
    });

    test("set_locale_from_cookie keeps the full locale list", async function (assert) {
      this.siteSettings.set_locale_from_cookie = true;
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.content_localization_supported_locales = "es";
      this.siteSettings.content_localization_language_switcher = "none";

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert
        .dom(".content-language-preferences-modal select option")
        .exists(
          { count: 4 },
          "the server honours any available locale, so offer them all"
        );
    });

    test("the interface language is read-only when nothing honours the cookie", async function (assert) {
      this.siteSettings.set_locale_from_cookie = false;
      this.siteSettings.content_localization_enabled = true;
      this.siteSettings.content_localization_supported_locales = "es";
      this.siteSettings.content_localization_language_switcher = "none";

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert.dom(".content-language-preferences-modal select").isDisabled();
      assert
        .dom(".content-language-preferences-modal select option")
        .exists(
          { count: 4 },
          "the read-only field still shows the full list so the current locale resolves"
        );
    });
  }
);

module(
  "Integration | Component | Modal | ContentLanguagePreferences | Logged in",
  function (hooks) {
    setupRenderingTest(hooks);

    test("shows the effective language instead of an excluded saved choice", async function (assert) {
      this.siteSettings.available_locales = ALL_LOCALES;
      this.siteSettings.allowed_user_locales = "ja";
      this.siteSettings.default_locale = "en";
      this.currentUser.setProperties({ locale: "fr", effective_locale: "en" });
      const noop = () => {};

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert
        .dom(".form-kit__field[data-name='interfaceLanguage'] select")
        .hasValue("en", "the fallback language is selected");
      assert
        .dom(
          ".form-kit__field[data-name='interfaceLanguage'] option[value='fr']"
        )
        .doesNotExist("the excluded language cannot be selected");
    });
  }
);

module(
  "Integration | Component | Modal | ContentLanguagePreferences | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.siteSettings.allowed_user_locales = "all";
      this.siteSettings.available_locales = [
        {
          name: "English",
          value: "en",
          native_name: "English",
          localized_name: "English",
        },
        {
          name: "French (Français)",
          value: "fr",
          native_name: "Français",
          localized_name: "French",
        },
        {
          name: "Japanese (日本語)",
          value: "ja",
          native_name: "日本語",
          localized_name: "Japanese",
        },
      ];
      this.currentUser.setProperties({
        locale: "en",
        effective_locale: "en",
        user_option: { understood_languages: ["en"] },
      });
    });

    test("picks the interface language, each with its own name below", async function (assert) {
      const noop = () => {};
      const field = ".form-kit__field[data-name='interfaceLanguage'] .d-select";

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert.dSelect(field).hasLabel("English");

      await dSelect(field).open();

      assert
        .dom(".d-select-locale__native", dSelect(field).optionElement("ja"))
        .hasText("日本語");

      await dSelect(field).select("fr");

      assert.dSelect(field).hasValue("fr");
    });

    test("picks understood languages, each with its own name below", async function (assert) {
      const noop = () => {};
      const field =
        ".form-kit__field[data-name='understoodLanguages'] .d-select";

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert.true(
        dSelect(field)
          .chips()
          .some((chip) => chip.value === "en")
      );

      await dSelect(field).open();

      assert
        .dom(".d-select-locale__native", dSelect(field).optionElement("ja"))
        .hasText("日本語");

      await dSelect(field).select("fr");

      assert.true(
        dSelect(field)
          .chips()
          .find((chip) => chip.value === "fr")
          ?.label.includes("French")
      );
    });

    test("names the understood languages picker by its field title", async function (assert) {
      const noop = () => {};

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      const field = ".form-kit__field[data-name='understoodLanguages']";
      const labelId = find(`${field} .form-kit__container-title`).id;

      assert
        .dom(dSelect(`${field} .d-select`).combobox())
        .hasAttribute("aria-labelledby", new RegExp(`\\b${labelId}\\b`));
    });

    test("picks understood languages with the old controls", async function (assert) {
      this.siteSettings.enable_new_select_controls = false;
      const noop = () => {};

      await render(
        <template>
          <ContentLanguagePreferences @closeModal={{noop}} @inline={{true}} />
        </template>
      );

      assert
        .dom(
          ".form-kit__field[data-name='understoodLanguages'] .select-kit.multi-select"
        )
        .exists("keeps select-kit's multi-select");
      assert
        .dom(".form-kit__field[data-name='understoodLanguages'] .d-select")
        .doesNotExist();

      await formKit().field("understoodLanguages").select("fr");

      assert.form().field("understoodLanguages").hasValue("en,fr");
    });
  }
);
