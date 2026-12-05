import { getOwner } from "@ember/owner";
import { click, find, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import ContentLanguagePreferencesModal from "discourse/components/modal/content-language-preferences";
import cookie, { removeCookie } from "discourse/lib/cookie";
import Session from "discourse/models/session";
import Site from "discourse/models/site";
import userFixtures from "discourse/tests/fixtures/user-fixtures";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("User Preferences - Interface", function (needs) {
  needs.user();

  let lastUserData;
  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      lastUserData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  test("font size change", async function (assert) {
    removeCookie("text_size");

    const savePreferences = async () => {
      assert.dom(".saved").doesNotExist("hasn't been saved yet");
      await click(".save-changes");
      assert.dom(".saved").exists("it displays the saved message");
      find(".saved").remove();
    };

    await visit("/u/eviltrout/preferences/interface");

    // Live changes without reload
    const textSize = selectKit(".text-size .combo-box");
    await textSize.expand();
    await textSize.selectRowByValue("larger");
    assert.dom(document.documentElement).hasClass("text-size-larger");

    await textSize.expand();
    await textSize.selectRowByValue("largest");
    assert.dom(document.documentElement).hasClass("text-size-largest");

    assert.strictEqual(cookie("text_size"), undefined, "cookie is not set");

    // Click save (by default this sets for all browsers, no cookie)
    await savePreferences();

    assert.strictEqual(cookie("text_size"), undefined, "cookie is not set");

    await textSize.expand();
    await textSize.selectRowByValue("larger");
    await click(".text-size input[type=checkbox]");

    await savePreferences();

    assert.strictEqual(cookie("text_size"), "larger|1", "cookie is set");
    await click(".text-size input[type=checkbox]");
    await textSize.expand();
    await textSize.selectRowByValue("largest");

    await savePreferences();
    assert.strictEqual(cookie("text_size"), undefined, "cookie is removed");

    removeCookie("text_size");
  });

  test("shows reset seen user tips popups button", async function (assert) {
    let site = Site.current();
    site.set("user_tips", { first_notification: 1 });

    await visit("/u/eviltrout/preferences/interface");

    assert
      .dom(".pref-reset-seen-user-tips")
      .exists("has reset seen user tips button");

    await click(".pref-reset-seen-user-tips");

    assert.deepEqual(lastUserData, {
      seen_popups: "",
      skip_new_user_tips: "false",
    });
  });

  test("limits interface choices and preserves the saved language", async function (assert) {
    await visit("/");
    const owner = getOwner(this);
    Object.assign(owner.lookup("service:site-settings"), {
      allowed_user_locales: "ja",
      default_locale: "en",
      content_localization_enabled: true,
      available_locales: [
        { name: "English", value: "en" },
        { name: "French", value: "fr" },
        { name: "German", value: "de" },
        { name: "日本語", value: "ja" },
      ],
    });
    await visit("/u/eviltrout/preferences/interface");
    owner.lookup("controller:preferences/interface").model.set("locale", "de");
    await settled();

    const interfaceLanguage = selectKit("#locale-selector");
    assert.strictEqual(interfaceLanguage.header().value(), "de");
    await interfaceLanguage.expand();
    assert.dom('#locale-selector-body [data-value="ja"]').exists();
    assert.dom('#locale-selector-body [data-value="en"]').exists();
    assert.dom('#locale-selector-body [data-value="fr"]').doesNotExist();
    await interfaceLanguage.collapse();

    await selectKit("#understood-languages-selector").expand();
    assert
      .dom('#understood-languages-selector-body [data-value="fr"]')
      .exists();
    await selectKit("#understood-languages-selector").collapse();

    await click(".save-changes");
    assert.strictEqual(lastUserData.locale, "de");
  });

  test("saves the selected theme", async function (assert) {
    Site.current().set("user_themes", [
      { theme_id: 1, name: "A Theme", default: true },
      { theme_id: 2, name: "Another Theme" },
    ]);

    await visit("/u/eviltrout/preferences/interface");

    assert
      .dom(".save-theme-alert")
      .doesNotExist("does not ask to save before a theme is chosen");

    const theme = selectKit(".theme .combo-box");
    await theme.expand();
    await theme.selectRowByValue(2);

    assert.strictEqual(theme.header().value(), "2", "shows the chosen theme");
    assert.dom(".save-theme-alert").exists("asks to save to change the theme");

    await click(".save-changes");

    assert.deepEqual(
      lastUserData["theme_ids[]"],
      ["2"],
      "saves the chosen theme as the default"
    );
  });
});

acceptance("Content language preferences", function (needs) {
  needs.user();
  needs.settings({
    allowed_user_locales: "all",
    available_locales: [
      { name: "English", value: "en" },
      { name: "Japanese (日本語)", value: "ja" },
    ],
  });

  test("keeps interface and understood languages independent", async function (assert) {
    await visit("/");

    const owner = getOwner(this);
    const currentUser = owner.lookup("service:current-user");
    currentUser.setProperties({
      effective_locale: "ja",
      locale: "ja",
      user_option: {
        automatically_translate: true,
        understood_languages: ["en"],
      },
    });

    const modalService = owner.lookup("service:modal");
    modalService.show(ContentLanguagePreferencesModal);
    await settled();

    await selectKit(
      ".form-kit__field[data-name='understoodLanguages'] .multi-select"
    ).expand();

    assert
      .dom(".form-kit__field[data-name='understoodLanguages']")
      .exists("the understood languages field is shown");
    assert
      .dom(
        ".form-kit__field[data-name='understoodLanguages'] .selected-choice[data-value='en']"
      )
      .exists("the explicitly understood language is selected")
      .isEnabled("the explicitly understood language can be removed");
    assert
      .dom(
        ".form-kit__field[data-name='understoodLanguages'] .select-kit-row[data-value='ja']"
      )
      .exists(
        "the interface language remains available as an understood language"
      );
  });
});

acceptance(
  "User Preferences Color Schemes (with default dark scheme)",
  function (needs) {
    needs.user();
    needs.pretender((server, helper) => {
      server.get("/color-scheme-stylesheet/2/2.json", () => {
        return helper.response({
          success: "OK",
        });
      });
      server.get("/color-scheme-stylesheet/3/2.json", () => {
        return helper.response({
          new_href: "3.css",
        });
      });
      server.get("/u/charlie.json", () => {
        return helper.response(userFixtures["/u/charlie.json"]);
      });
    });

    needs.hooks.beforeEach(() => {
      document
        .querySelectorAll("meta[name='discourse_theme_id']")
        .forEach((el) => el.remove());

      let meta = document.createElement("meta");
      meta.name = "discourse_theme_id";
      meta.content = "2";
      document.getElementsByTagName("head")[0].appendChild(meta);
    });

    needs.hooks.afterEach(() => {
      document
        .querySelectorAll("meta[name='discourse_theme_id']")
        .forEach((el) => el.remove());
    });

    test("no color scheme picker by default", async function (assert) {
      let site = Site.current();
      site.set("user_color_schemes", []);

      await visit("/u/eviltrout/preferences/interface");
      assert.dom(".control-group.color-scheme").doesNotExist();
    });

    test("light color scheme picker", async function (assert) {
      let site = Site.current();
      site.set("user_color_schemes", [{ id: 2, name: "Cool Breeze" }]);

      await visit("/u/eviltrout/preferences/interface");
      assert.dom(".light-color-scheme").exists("has regular picker dropdown");
      assert
        .dom(".dark-color-scheme")
        .doesNotExist("does not have a dark color scheme picker");
    });

    test("light color scheme defaults to custom scheme selected by user", async function (assert) {
      let site = Site.current();
      let session = Session.current();
      session.userColorSchemeId = 2;
      site.set("user_color_schemes", [{ id: 2, name: "Cool Breeze" }]);

      await visit("/u/eviltrout/preferences/interface");
      assert.dom(".light-color-scheme").exists("has light scheme dropdown");
      assert
        .dom(".light-color-scheme .selected-name")
        .hasAttribute(
          "data-value",
          session.userColorSchemeId.toString(),
          "user's selected color scheme is selected value in light scheme dropdown"
        );
    });

    test("always display 'Theme default'", async function (assert) {
      let meta = document.createElement("meta");
      meta.name = "discourse_theme_id";
      meta.content = "1";
      document.getElementsByTagName("head")[0].appendChild(meta);

      let session = Session.current();
      session.userColorSchemeId = -1;

      let site = Site.current();
      site.set("user_themes", [
        { theme_id: 1, name: "A Theme", color_scheme_id: 2, default: true },
      ]);

      site.set("user_color_schemes", [{ id: 3, name: "A Color Scheme" }]);

      await visit("/u/eviltrout/preferences/interface");

      assert.dom(".light-color-scheme").exists("has regular dropdown");
      const dropdownObject = selectKit(".light-color-scheme .select-kit");
      assert.strictEqual(dropdownObject.header().value(), "-1");
      assert.strictEqual(
        dropdownObject.header().label(),
        i18n("user.color_schemes.default_description")
      );

      await dropdownObject.expand();
      assert.strictEqual(dropdownObject.rows().length, 2);
    });

    test("light and dark color scheme pickers", async function (assert) {
      let site = Site.current();
      let session = Session.current();
      session.userDarkSchemeId = 1; // same as default set in site settings

      site.set("default_dark_color_scheme", { id: 1, name: "Dark" });
      site.set("user_color_schemes", [
        { id: 2, name: "Cool Breeze" },
        { id: 3, name: "Dark Night", is_dark: true },
      ]);

      const savePreferences = async () => {
        assert.dom(".saved").doesNotExist("hasn't been saved yet");
        await click(".save-changes");
        assert.dom(".saved").exists("displays the saved message");
        find(".saved").remove();
      };

      await visit("/u/eviltrout/preferences/interface");

      // force light mode, otherwise mode is ambiguous
      const interfaceColor = this.container.lookup("service:interface-color");
      interfaceColor.forceLightMode();

      assert.dom(".light-color-scheme").exists("has regular dropdown");
      assert.dom(".dark-color-scheme").exists("has dark color scheme dropdown");
      assert
        .dom(".dark-color-scheme .selected-name")
        .hasAttribute(
          "data-value",
          session.userDarkSchemeId.toString(),
          "sets site default as selected dark scheme"
        );

      removeCookie("color_scheme_id");
      removeCookie("dark_scheme_id");

      await selectKit(".light-color-scheme .combobox").expand();
      await selectKit(".light-color-scheme .combobox").selectRowByValue(2);
      assert.strictEqual(
        cookie("color_scheme_id"),
        undefined,
        "cookie is not set"
      );
      assert.strictEqual(
        cookie("dark_scheme_id"),
        undefined,
        "cookie is not set"
      );
      assert
        .dom(".color-scheme-checkbox input:checked")
        .exists("defaults to storing values in user options");

      await savePreferences();
      assert.strictEqual(
        cookie("color_scheme_id"),
        undefined,
        "cookie is unchanged"
      );
      assert.strictEqual(
        cookie("dark_scheme_id"),
        undefined,
        "cookie is unchanged"
      );

      // Switch to saving changes in cookies
      await click(".color-scheme-checkbox input[type=checkbox]");
      await savePreferences();
      assert.strictEqual(cookie("color_scheme_id"), "2", "cookie is set");

      // dark scheme
      await selectKit(".dark-color-scheme .combobox").expand();
      assert.true(
        selectKit(".dark-color-scheme .combobox").rowByValue(3).exists(),
        "user selectable dark scheme is included"
      );

      await click("button.undo-preview");
      assert.strictEqual(
        selectKit(".light-color-scheme .combobox").header().value(),
        null,
        "resets light scheme dropdown"
      );

      assert.strictEqual(
        selectKit(".dark-color-scheme .combobox").header().value(),
        session.userDarkSchemeId.toString(),
        "resets dark scheme dropdown"
      );
    });

    test("preview the color scheme only in current user's profile", async function (assert) {
      let site = Site.current();
      site.set("user_themes", [
        {
          theme_id: 2,
          name: "Cool Theme",
          color_scheme_id: 3,
          dark_color_scheme_id: 1,
        },
      ]);

      site.set("default_dark_color_scheme", { id: 1, name: "Dark" });
      site.set("user_color_schemes", [
        { id: 2, name: "Cool Breeze" },
        { id: 3, name: "Dark Night", is_dark: true },
      ]);

      await visit("/u/eviltrout/preferences/interface");

      // force light mode, otherwise mode is ambiguous
      this.container.lookup("service:interface-color").forceLightMode();

      await selectKit(".light-color-scheme .combobox").expand();
      await selectKit(".light-color-scheme .combobox").selectRowByValue(3);

      assert
        .dom("link#cs-preview-light", document.body)
        .hasAttribute("href", "3.css", "correct stylesheet loaded");

      document.querySelector("link#cs-preview-light").remove();
      document.querySelector("link#cs-preview-dark").remove();

      await visit("/u/charlie/preferences/interface");

      await selectKit(".light-color-scheme .combobox").expand();
      await selectKit(".light-color-scheme .combobox").selectRowByValue(3);

      assert
        .dom("link#cs-preview-light", document.body)
        .doesNotExist("stylesheet not loaded");
    });
  }
);

acceptance(
  "User Preferences Color Schemes with the new select controls",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true });
    needs.pretender((server, helper) => {
      server.get("/color-scheme-stylesheet/2/2.json", () =>
        helper.response({ success: "OK" })
      );
      server.get("/color-scheme-stylesheet/3/2.json", () =>
        helper.response({ new_href: "3.css" })
      );
      server.get("/u/charlie.json", () =>
        helper.response(userFixtures["/u/charlie.json"])
      );
    });

    needs.hooks.beforeEach(() => {
      const meta = document.createElement("meta");
      meta.name = "discourse_theme_id";
      meta.content = "2";
      document.head.appendChild(meta);
    });

    needs.hooks.afterEach(() => {
      document
        .querySelectorAll("meta[name='discourse_theme_id']")
        .forEach((el) => el.remove());
      removeCookie("color_scheme_id");
      removeCookie("dark_scheme_id");
    });

    const LIGHT = ".light-color-scheme .d-select[data-trigger]";
    const DARK = ".dark-color-scheme .d-select[data-trigger]";

    test("puts the mode first, with its hint under it, then the two palettes", async function (assert) {
      const site = Site.current();
      const session = Session.current();
      session.userColorSchemeId = null;
      session.userDarkSchemeId = 1;

      site.set("default_dark_color_scheme", { id: 1, name: "Dark" });
      site.set("user_color_schemes", [
        { id: 2, name: "Cool Breeze" },
        { id: 3, name: "Dark Night", is_dark: true },
      ]);

      await visit("/u/eviltrout/preferences/interface");

      assert.deepEqual(
        [...document.querySelectorAll(".color-scheme .control-subgroup")].map(
          (group) => group.classList[1]
        ),
        ["interface-color-mode", "light-color-scheme", "dark-color-scheme"],
        "read in the order they are shown"
      );

      const hint = i18n("user.color_schemes.interface_mode_instructions");
      assert.dom(".interface-color-mode").includesText(hint);
      assert.strictEqual(
        [...document.querySelectorAll(".color-scheme .instructions")].filter(
          (element) => element.textContent.includes(hint)
        ).length,
        1,
        "the hint is shown once"
      );
    });

    test("names the mode select with its caption", async function (assert) {
      const site = Site.current();
      Session.current().userDarkSchemeId = 1;
      site.set("default_dark_color_scheme", { id: 1, name: "Dark" });
      site.set("user_color_schemes", [
        { id: 2, name: "Cool Breeze" },
        { id: 3, name: "Dark Night", is_dark: true },
      ]);

      await visit("/u/eviltrout/preferences/interface");

      assert
        .dom(".interface-color-mode [role='combobox']")
        .hasAria("labelledby", "user-interface-color-mode-label");
      assert
        .dom("#user-interface-color-mode-label")
        .hasText(i18n("user.color_schemes.interface_mode"));
    });

    test("marks the palettes in use while another is picked, until it's saved", async function (assert) {
      const site = Site.current();
      const session = Session.current();
      session.userColorSchemeId = null;
      session.userDarkSchemeId = 1; // the site's default dark palette

      site.set("default_dark_color_scheme", { id: 1, name: "Dark" });
      site.set("user_color_schemes", [
        { id: 2, name: "Cool Breeze" },
        { id: 3, name: "Dark Night", is_dark: true },
      ]);

      await visit("/u/eviltrout/preferences/interface");

      assert
        .dSelect(LIGHT)
        .hasName("Theme default", "nothing chosen reads as the theme's");
      assert
        .dSelect(DARK)
        .hasName("Theme default", "so does the site's default dark palette");

      const light = dSelect(LIGHT);
      await light.open();
      await light.select(2);

      assert.dSelect(LIGHT).hasName("Cool Breeze");
      await light.open();
      assert
        .dom("[role='option'][data-value='-1'] .d-select__option-description")
        .hasText("Active", "the palette in use until the pick is saved");
      assert
        .dom("[role='option'][data-value='2'] .d-select__option-description")
        .doesNotExist();
      await light.close();

      await click(".save-changes");

      await light.open();
      assert
        .dom("[role='option'][data-value='2'] .d-select__option-description")
        .hasText("Active", "saved, the pick is the palette in use");
      await light.close();

      const dark = dSelect(DARK);
      await dark.open();
      assert.dSelect(DARK).hasOptions([-1, 3], "only dark palettes");
    });
  }
);

acceptance(
  "User Preferences - Interface | new select controls",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true });

    let putRequestData;

    needs.pretender((server, helper) => {
      server.put("/u/eviltrout.json", (request) => {
        putRequestData = helper.parsePostData(request.requestBody);
        return helper.response({ user: {} });
      });
    });

    needs.hooks.afterEach(() => {
      putRequestData = null;
      removeCookie("text_size");
    });

    test("names each select with its caption", async function (assert) {
      await visit("/u/eviltrout/preferences/interface");

      for (const id of [
        "text-size-selector",
        "home-selector",
        "user-title-count-mode",
        "user-send-shortcut",
        "bookmark-after-notification-mode",
      ]) {
        assert
          .dom(`#${id}`)
          .hasAttribute("role", "combobox")
          .hasAria("labelledby", `${id}-label`);
      }
      assert
        .dom("#text-size-selector-label")
        .hasText(i18n("user.text_size.title"));
    });

    test("previews a picked text size at once", async function (assert) {
      removeCookie("text_size");
      await visit("/u/eviltrout/preferences/interface");
      await dSelect(".text-size .d-select").select("larger");

      assert.dom(document.documentElement).hasClass("text-size-larger");
      assert.dom("#text-size-selector").hasText(i18n("user.text_size.larger"));
    });

    test("saves the picked choices", async function (assert) {
      await visit("/u/eviltrout/preferences/interface");
      await dSelect("[data-setting-name='user-page-title'] .d-select").select(
        "contextual"
      );
      await dSelect(
        "[data-setting-name='user-send-shortcut'] .d-select"
      ).select("meta_enter");
      await dSelect(
        "[data-setting-name='user-bookmark-after-notification'] .d-select"
      ).select(2);
      await click(".save-changes");

      assert.strictEqual(putRequestData.title_count_mode, "contextual");
      assert.strictEqual(putRequestData.send_shortcut, "meta_enter");
      assert.strictEqual(putRequestData.bookmark_auto_delete_preference, "2");
    });

    test("limits the interface languages, offers the site default and keeps the saved one", async function (assert) {
      await visit("/");
      const owner = getOwner(this);
      Object.assign(owner.lookup("service:site-settings"), {
        allowed_user_locales: "ja",
        default_locale: "en",
        content_localization_enabled: true,
        available_locales: [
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
            name: "German (Deutsch)",
            value: "de",
            native_name: "Deutsch",
            localized_name: "German",
          },
          {
            name: "Japanese (日本語)",
            value: "ja",
            native_name: "日本語",
            localized_name: "Japanese",
          },
        ],
      });
      await visit("/u/eviltrout/preferences/interface");
      owner
        .lookup("controller:preferences/interface")
        .model.set("locale", "de");
      await settled();

      assert
        .dom("#locale-selector")
        .hasAria("labelledby", "locale-selector-label");
      assert
        .dom("#understood-languages-selector")
        .hasAria("labelledby", "understood-languages-selector-label");
      assert.dSelect(".pref-locale .d-select").hasValue("de");

      await dSelect(".pref-locale .d-select").open();
      assert
        .dom(".d-select__option.--none")
        .hasText(i18n("user.locale.default"));
      assert
        .dSelect(".pref-locale .d-select")
        .hasOptions(
          ["", "en", "de", "ja"],
          "the site default, then the allowed, default and saved languages"
        );
      await dSelect(".pref-locale .d-select").close();

      await dSelect(".pref-understood-languages .d-select").select("fr");
      await click(".save-changes");

      assert.strictEqual(putRequestData.locale, "de");
      assert.deepEqual(putRequestData["understood_languages[]"], ["fr"]);
    });

    test("saves the picked theme", async function (assert) {
      Site.current().set("user_themes", [
        { theme_id: 1, name: "A Theme", default: true },
        { theme_id: 2, name: "Another Theme" },
      ]);

      await visit("/u/eviltrout/preferences/interface");

      assert
        .dom("[data-setting-name='user-theme'] [role='combobox']")
        .hasAria("labelledby", "user-theme-label");

      await dSelect("[data-setting-name='user-theme'] .d-select").select(2);

      assert
        .dom(".save-theme-alert")
        .exists("asks to save to change the theme");

      await click(".save-changes");

      assert.deepEqual(putRequestData["theme_ids[]"], ["2"]);
    });
  }
);
