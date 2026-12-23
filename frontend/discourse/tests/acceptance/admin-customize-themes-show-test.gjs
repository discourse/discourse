import {
  click,
  currentURL,
  fillIn,
  findAll,
  triggerEvent,
  visit,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { language } from "@codemirror/language";
import { test } from "qunit";
import sinon from "sinon";
import { withPluginApi } from "discourse/lib/plugin-api";
import { capabilities } from "discourse/services/capabilities";
import {
  codeEditorValue,
  codeEditorView,
  fillInCodeEditor,
} from "discourse/tests/helpers/code-editor-helper";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance, createFile } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - Customize - Themes - Show", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/themes", () => {
      const localTheme = {
        id: 43,
        name: "Local custom theme",
        default: false,
        component: false,
        user_selectable: false,
        enabled: true,
        supported: true,
        settings: [],
        theme_fields: [
          {
            name: "header",
            target: "email",
            value: "<header>Email header content</header>",
            type_id: 0,
          },
          {
            name: "footer",
            target: "email",
            value: "<footer>Email footer content</footer>",
            type_id: 0,
          },
        ],
        child_themes: [],
        parent_themes: [],
        remote_theme: null,
      };
      return helper.response({
        themes: [
          localTheme,
          {
            id: -1,
            name: "Foundation",
            description:
              "The classic Discourse theme that is well-suited to customization for your community’s specific needs.",
            created_at: "2025-06-11T23:50:31.187Z",
            updated_at: "2025-06-12T03:09:26.162Z",
            default: true,
            component: false,
            color_scheme_id: 6,
            user_selectable: false,
            auto_update: false,
            remote_theme_id: null,
            settings: [],
            supported: true,
            enabled: true,
            theme_fields: [
              {
                name: "screenshot_light",
                target: "common",
                value: "",
                type_id: 7,
                upload_id: 83,
                url: "/uploads/default/original/1X/f8a61b9a0bfac672daec9e401787812f8c5e28df.png",
                filename: "light.png",
              },
              {
                name: "screenshot_dark",
                target: "common",
                value: "",
                type_id: 7,
                upload_id: 84,
                url: "/uploads/default/original/1X/783d7817fd5e44b15d3532ffb13d2f70174a039f.png",
                filename: "dark.png",
              },
              {
                name: "header",
                target: "email",
                value: "<header>Email header content</header>",
                type_id: 0,
              },
              {
                name: "footer",
                target: "email",
                value: "<footer>Email footer content</footer>",
                type_id: 0,
              },
              {
                name: "en",
                target: "translations",
                value:
                  'en:\n  theme_metadata:\n    description: "The classic Discourse theme that is well-suited to customization for your community’s specific needs."\n',
                type_id: 5,
              },
            ],
            screenshot_light_url:
              "/uploads/default/original/1X/f8a61b9a0bfac672daec9e401787812f8c5e28df.png",
            system: true,
            color_scheme: null,
            user: {
              id: -1,
              username: "system",
              name: "system",
              avatar_template: "/images/discourse-logo-sketch-small.png",
              title: null,
            },
            child_themes: [],
            parent_themes: [],
            remote_theme: null,
            translations: [
              {
                key: "theme_metadata.description",
                value: "The classic Discourse theme...",
                default: "The classic Discourse theme...",
              },
            ],
          },
          {
            id: 42,
            name: "Git theme",
            created_at: "2025-06-11T23:50:31.187Z",
            updated_at: "2025-06-12T03:09:26.162Z",
            default: false,
            component: false,
            user_selectable: false,
            auto_update: false,
            remote_theme_id: 42,
            settings: [],
            supported: true,
            enabled: true,
            theme_fields: [],
            system: false,
            color_scheme: null,
            user: {
              id: -1,
              username: "system",
              name: "system",
              avatar_template: "/images/discourse-logo-sketch-small.png",
              title: null,
            },
            child_themes: [],
            parent_themes: [],
            remote_theme: {
              id: 42,
              remote_url: "https://github.com/example/theme.git",
              remote_version: "def456",
              local_version: "abc123",
              commits_behind: 2,
              branch: "main",
              is_git: true,
              local_compat_ref: "d-compat/2026.5",
              remote_compat_ref: "d-compat/2026.5",
            },
            translations: [],
          },
        ],
      });
    });

    server.get("/admin/config/customize/themes", () => {
      return helper.response({ themes: [] });
    });
  });

  // parity: themes.show.plugin-outlets
  test("admin-customize-theme-included-components-setting plugin outlet", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "admin-customize-theme-included-components-setting",
        <template>
          <p class="custom-element-in-place-of-included-components">
            This is a custom element that replaces the included components
            setting.
          </p>
        </template>
      );
    });

    await visit("/admin/customize/themes/-1");
    assert
      .dom(".included-components-setting .select-kit")
      .doesNotExist(
        "the included components setting is replaced by a custom element"
      );
    assert
      .dom(
        ".included-components-setting .custom-element-in-place-of-included-components"
      )
      .hasText(
        "This is a custom element that replaces the included components setting."
      );
  });

  // parity: themes.show.plugin-outlets
  test("admin-customize-theme-translation-selector plugin outlet exposes the theme", async function (assert) {
    withPluginApi((api) => {
      api.renderInOutlet(
        "admin-customize-theme-translation-selector",
        <template>
          <span class="theme-translation-outlet-test">
            theme:{{@outletArgs.theme.id}}
          </span>
        </template>
      );
    });

    await visit("/admin/customize/themes/-1");
    assert
      .dom(".translation-selector-container .theme-translation-outlet-test")
      .hasText(
        "theme:-1",
        "the theme id is exposed via outletArgs on the translation selector outlet"
      );
  });

  // parity: themes.show.email-preview-advanced
  test("controls email theme editing, preview link, and advanced state", async function (assert) {
    await visit("/admin/customize/themes/43/email/header/edit");
    assert.strictEqual(
      currentURL(),
      "/admin/customize/themes/43",
      "disabled email editors redirect back to the theme page"
    );

    await visit("/admin/customize/themes/43/common/scss/edit");
    await click(".d-toggle-switch__checkbox");
    assert
      .dom('.edit-main-nav a[href*="/email/"]')
      .doesNotExist("disabled branding has no email tab");
    await click(".d-toggle-switch__checkbox");

    this.siteSettings.enable_email_theme_header_and_footer = true;
    await visit("/admin/customize/themes/-1/common/scss/edit");
    assert
      .dom('.edit-main-nav a[href*="/email/"]')
      .doesNotExist("built-in themes have no editable email tab");

    await visit("/admin/customize/themes/43/email/header/edit");
    assert.strictEqual(
      codeEditorValue(".theme-editor__code"),
      "<header>Email header content</header>",
      "loads the header"
    );
    assert
      .dom(".d-toggle-switch__checkbox")
      .hasAttribute(
        "aria-checked",
        "false",
        "email tab does not force advanced mode on"
      );
    assert
      .dom(".preview-link")
      .hasAttribute(
        "href",
        "/admin/email/preview?theme_id=43&email_type=test_email",
        "links email fields to the email preview tool"
      );

    await click(
      '.theme-editor__fields a[href="/admin/customize/themes/43/email/footer/edit"]'
    );
    assert.strictEqual(
      codeEditorValue(".theme-editor__code"),
      "<footer>Email footer content</footer>",
      "loads the footer"
    );
    assert.strictEqual(
      codeEditorView(".theme-editor__code").state.facet(language)?.name,
      "html",
      "keeps HTML mode"
    );
    assert
      .dom(".theme-editor__code")
      .hasClass("code-editor", "keeps code editor styling");

    await click(
      '.theme-editor__fields a[href="/admin/customize/themes/43/email/footer_text/edit"]'
    );
    assert.strictEqual(
      codeEditorView(".theme-editor__code").state.facet(language),
      null,
      "plain-text overrides use text mode"
    );

    await click(".d-toggle-switch__checkbox");
    await click(
      '.edit-main-nav a[href="/admin/customize/themes/43/common/scss/edit"]'
    );
    assert
      .dom(".d-toggle-switch__checkbox")
      .hasAttribute(
        "aria-checked",
        "true",
        "retains user-toggled advanced mode"
      );
    assert
      .dom(".preview-link")
      .hasAttribute(
        "href",
        "/admin/themes/43/preview",
        "uses forum preview for non-email fields"
      );
    assert
      .dom(
        '.edit-main-nav a[href="/admin/customize/themes/43/email/header/edit"]'
      )
      .exists("the email tab remains visible");
  });

  // parity: themes.show.pinned-ref
  test("shows the compatibility-pinned ref for the pending update", async function (assert) {
    await visit("/admin/customize/themes/42");

    assert
      .dom(".status-message")
      .includesText(
        "Theme is 2 commits behind d-compat/2026.5",
        "the compat ref is interpolated into the commits-behind message"
      );
    assert
      .dom(".status-message code")
      .hasText("d-compat/2026.5", "the ref is rendered inside a code tag");
  });
});

/** Serves a theme holding palette 1 (light) and 2 (dark), and records what it saves. */
function setupColorPalettes(needs) {
  const savedThemes = [];

  needs.pretender((server, helper) => {
    const theme = {
      id: 7,
      name: "Palette theme",
      default: false,
      component: false,
      color_scheme_id: 1,
      dark_color_scheme_id: 2,
      user_selectable: false,
      auto_update: false,
      remote_theme_id: null,
      settings: [],
      supported: true,
      enabled: true,
      theme_fields: [],
      system: false,
      color_scheme: null,
      child_themes: [],
      parent_themes: [],
      remote_theme: null,
      translations: [],
    };

    server.get("/admin/themes", () => {
      return helper.response({
        themes: [theme],
        extras: {
          color_schemes: [
            { id: 1, name: "Morning" },
            { id: 2, name: "Night", is_dark: true },
            { id: 3, name: "Noon" },
            { id: 4, name: "Midnight", is_dark: true },
          ],
        },
      });
    });

    server.put("/admin/themes/7", (request) => {
      const saved = JSON.parse(request.requestBody).theme;
      savedThemes.push(saved);
      return helper.response({ theme: { ...theme, ...saved } });
    });

    server.get("/admin/config/customize/themes", () => {
      return helper.response({ themes: [] });
    });
  });

  needs.hooks.beforeEach(() => (savedThemes.length = 0));
  return savedThemes;
}

acceptance(
  "Admin - Customize - Themes - Show - Color palettes",
  function (needs) {
    needs.user();

    const savedThemes = setupColorPalettes(needs);

    // parity: themes.show.color-palettes
    test("saves the selected light color palette", async function (assert) {
      await visit("/admin/customize/themes/7");

      assert
        .dom(".submit-light-edit")
        .doesNotExist("does not offer to save an unchanged palette");

      const lightPalette = selectKit(
        ".theme-settings__light-color-scheme .color-palette-picker"
      );
      await lightPalette.expand();
      await lightPalette.selectRowByValue(3);

      assert.strictEqual(
        lightPalette.header().value(),
        "3",
        "shows the chosen palette"
      );

      await click(".submit-light-edit");

      assert.deepEqual(
        savedThemes,
        [{ color_scheme_id: 3 }],
        "saves the chosen palette as the light palette"
      );
    });

    // parity: themes.show.color-palettes
    test("saves the selected dark color palette", async function (assert) {
      await visit("/admin/customize/themes/7");

      assert
        .dom(".submit-dark-edit")
        .doesNotExist("does not offer to save an unchanged palette");

      const darkPalette = selectKit(
        ".theme-settings__dark-color-scheme .color-palette-picker"
      );
      await darkPalette.expand();
      await darkPalette.selectRowByValue(4);

      assert.strictEqual(
        darkPalette.header().value(),
        "4",
        "shows the chosen palette"
      );

      await click(".submit-dark-edit");

      assert.deepEqual(
        savedThemes,
        [{ dark_color_scheme_id: 4 }],
        "saves the chosen palette as the dark palette"
      );
    });
  }
);

acceptance(
  "Admin - Customize - Themes - Translation refresh",
  function (needs) {
    needs.user();
    needs.settings({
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
      ],
    });

    let greeting,
      holdTranslations,
      translationRequest,
      collectionLocale,
      themeCollectionRequests;
    needs.hooks.beforeEach(() => {
      greeting = "Original greeting";
      holdTranslations = false;
      translationRequest = null;
      collectionLocale = "en";
      themeCollectionRequests = 0;
    });
    needs.pretender((server, helper) => {
      server.get("/admin/themes", () => {
        themeCollectionRequests++;
        return helper.response({
          themes: [
            {
              id: 7,
              translations_locale: collectionLocale,
              name: "Translated objects",
              component: false,
              theme_fields: [],
              child_themes: [],
              parent_themes: [],
              settings: [
                {
                  setting: "cards",
                  type: "objects",
                  default: [],
                  value: [],
                  objects_schema: {
                    name: "card",
                    properties: {
                      title: { type: "string", translatable: true },
                    },
                  },
                },
              ],
              translations: [
                { key: "greeting", value: greeting, default: greeting },
              ],
            },
            {
              id: 8,
              translations_locale: collectionLocale,
              name: "Other theme",
              component: false,
              theme_fields: [],
              child_themes: [],
              parent_themes: [],
              settings: [],
              translations: [
                {
                  key: "greeting",
                  value:
                    collectionLocale === "fr"
                      ? "Bonjour"
                      : "Other theme greeting",
                  default:
                    collectionLocale === "fr"
                      ? "Bonjour"
                      : "Other theme greeting",
                },
              ],
            },
          ],
          extras: { locale: collectionLocale },
        });
      });
      server.get(
        "/admin/themes/7/translations/en",
        (request) => {
          translationRequest = request;
          return helper.response({
            translations: [
              { key: "greeting", value: greeting, default: greeting },
            ],
          });
        },
        () => holdTranslations
      );
      server.get(
        "/admin/themes/8/translations/fr",
        (request) => {
          translationRequest = request;
          return helper.response({
            translations: [
              { key: "greeting", value: "Bonjour", default: "Bonjour" },
            ],
          });
        },
        () => holdTranslations
      );
      server.get("/admin/config/customize/themes", () =>
        helper.response({
          themes: [
            { id: 7, name: "Translated objects", component: false },
            { id: 8, name: "Other theme", component: false },
          ],
        })
      );
      server.get("/admin/themes/8/translations/en", () =>
        helper.response({
          translations: [
            {
              key: "greeting",
              value: "Other theme greeting",
              default: "Other theme greeting",
            },
          ],
        })
      );
      server.get("/admin/themes/7/translations/fr", () =>
        helper.response({
          translations: [
            {
              key: "greeting",
              value: "Bonjour objets",
              default: "Bonjour objets",
            },
          ],
        })
      );
      server.get("/admin/themes/7/objects_setting_metadata/cards.json", () =>
        helper.response({})
      );
    });

    // parity: themes.translations.state
    test("keeps an unsaved translation when returning from the object editor", async function (assert) {
      await visit("/admin/customize/themes/7");
      await fillIn(".theme-translation textarea", "Unsaved greeting");
      await click('[data-setting="cards"] .setting-value-edit-button');
      await click(".customize-show-schema__back");

      assert.dom(".theme-translation textarea").hasValue("Unsaved greeting");
      assert.dom(".theme-translation .setting-controls .btn-success").exists();
    });

    // parity: themes.translations.state
    test("a delayed response cannot populate another theme after navigation", async function (assert) {
      holdTranslations = true;
      const firstVisit = visit("/admin/customize/themes/7");
      await waitUntil(() => translationRequest);
      const secondVisit = visit("/admin/customize/themes/8");
      await waitUntil(() => currentURL() === "/admin/customize/themes/8");
      pretender.resolve(translationRequest);
      await Promise.all([firstVisit, secondVisit]);

      assert
        .dom(".theme-translation textarea")
        .hasValue("Other theme greeting");
    });

    // parity: themes.translations.state
    test("returning to a theme keeps its selected locale and translation text in sync", async function (assert) {
      await visit("/admin/customize/themes/8");
      const selector = selectKit(".translation-selector");
      await selector.expand();
      holdTranslations = true;
      const localeChange = selector.selectRowByValue("fr");
      await waitUntil(() => translationRequest);
      const pendingRequest = translationRequest;
      holdTranslations = false;
      const otherVisit = visit("/admin/customize/themes/7");
      await waitUntil(() => currentURL() === "/admin/customize/themes/7");
      pretender.resolve(pendingRequest);
      await Promise.all([localeChange, otherVisit]);

      assert.dom(".theme-translation textarea").hasValue("Original greeting");
      await visit("/admin/customize/themes/8");
      assert.strictEqual(
        selectKit(".translation-selector").header().value(),
        "fr"
      );
      assert.dom(".theme-translation textarea").hasValue("Bonjour");
    });

    test("picks the translations' language with the new select", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;

      await visit("/admin/customize/themes/8");
      const select = dSelect(".translation-selector");

      assert.dSelect(".translation-selector").hasValue("en");

      await select.select("fr");

      assert.dom(".theme-translation textarea").hasValue("Bonjour");
    });

    // parity: themes.translations.state
    test("theme-card navigation preserves French text with the selected French locale", async function (assert) {
      await visit("/admin/customize/themes/8");
      const selector = selectKit(".translation-selector");
      await selector.expand();
      await selector.selectRowByValue("fr");
      assert.dom(".theme-translation textarea").hasValue("Bonjour");

      await click(".back-to-themes-and-components a");
      await click('.theme-card__title[href="/admin/customize/themes/7"]');
      await click(".back-to-themes-and-components a");
      await click('.theme-card__title[href="/admin/customize/themes/8"]');

      assert.true(
        themeCollectionRequests > 1,
        "the theme collection was fetched again"
      );
      assert.strictEqual(
        selectKit(".translation-selector").header().value(),
        "fr"
      );
      assert.dom(".theme-translation textarea").hasValue("Bonjour");
    });

    // parity: themes.translations.state
    test("theme-card navigation preserves English text when the collection locale is French", async function (assert) {
      collectionLocale = "fr";
      await visit("/admin/customize/themes/8");
      const selector = selectKit(".translation-selector");
      await selector.expand();
      await selector.selectRowByValue("en");
      assert
        .dom(".theme-translation textarea")
        .hasValue("Other theme greeting");

      await click(".back-to-themes-and-components a");
      await click('.theme-card__title[href="/admin/customize/themes/7"]');
      await click(".back-to-themes-and-components a");
      await click('.theme-card__title[href="/admin/customize/themes/8"]');

      assert.true(
        themeCollectionRequests > 1,
        "the theme collection was fetched again"
      );
      assert.strictEqual(
        selectKit(".translation-selector").header().value(),
        "en"
      );
      assert
        .dom(".theme-translation textarea")
        .hasValue("Other theme greeting");
    });

    // parity: themes.translations.state
    test("refreshes translations when returning without a draft", async function (assert) {
      await visit("/admin/customize/themes/7");
      await click('[data-setting="cards"] .setting-value-edit-button');
      greeting = "Updated object greeting";
      await click(".customize-show-schema__back");

      assert.dom(".theme-translation textarea").hasValue(greeting);
    });
  }
);

acceptance(
  "Admin - Customize - Themes - Show - Color palettes with the new select controls",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true });

    const savedThemes = setupColorPalettes(needs);

    test("saves the light and dark color palettes picked with the new select", async function (assert) {
      await visit("/admin/customize/themes/7");

      const field =
        ".theme-settings__light-color-scheme .d-select[data-trigger]";
      assert.dSelect(field).hasName("Morning");

      const select = dSelect(field);
      await select.open();

      assert.dSelect(select).hasNoneOption("Light (default)");
      await select.select(3);

      await select.open();
      assert
        .dSelect(select)
        .hasOptionDescription(
          1,
          "Active",
          "the saved palette stays marked until the pick is saved"
        );
      await select.close();

      await click(".submit-light-edit");

      assert.deepEqual(savedThemes, [{ color_scheme_id: 3 }]);

      const darkField =
        ".theme-settings__dark-color-scheme .d-select[data-trigger]";
      assert.dSelect(darkField).hasName("Night");

      await dSelect(darkField).select(4);
      await click(".submit-dark-edit");

      assert.deepEqual(savedThemes, [
        { color_scheme_id: 3 },
        { dark_color_scheme_id: 4 },
      ]);
    });
  }
);

acceptance("Admin - Customize - Themes - Show - Actions", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/config/customize/themes", () =>
      helper.response({ themes: [] })
    );
  });

  const gitRemote = {
    id: 1,
    is_git: true,
    remote_url: "https://github.com/discourse/sunset.git",
    commits_behind: 0,
  };
  const failure = () => response(422, { errors: ["That didn't work"] });
  const failureMessage = "An error occurred: That didn't work";

  let theme;

  function visitTheme(properties, { path = "", others = [], extras } = {}) {
    theme = {
      id: 7,
      name: "Sunset",
      component: false,
      default: false,
      enabled: true,
      supported: true,
      settings: [],
      theme_fields: [],
      child_themes: [],
      parent_themes: [],
      user: { id: 1, username: "sam", avatar_template: "/images/avatar.png" },
      ...properties,
    };
    pretender.get("/admin/themes", () =>
      response({ themes: [theme, ...others], extras })
    );
    return visit(`/admin/customize/themes/7${path}`);
  }

  function stepSaves(assert, result = {}) {
    pretender.put("/admin/themes/7", ({ requestBody }) => {
      const saved = JSON.parse(requestBody).theme;
      assert.step(JSON.stringify(saved));
      theme = { ...theme, ...saved, ...result };
      return response({ theme });
    });
  }

  function button(label) {
    return findAll(".admin-customize-themes-show .btn").find(
      (element) => element.textContent.trim() === i18n(label)
    );
  }

  function checkbox(label) {
    return findAll(".inline-edit").find(
      (element) => element.textContent.trim() === i18n(label)
    );
  }

  // parity: themes.show.check-updates
  test("checking for updates offers the ones it finds", async function (assert) {
    stepSaves(assert, { remote_theme: { ...gitRemote, commits_behind: 2 } });

    await visitTheme({ remote_theme: gitRemote });
    await click(button("admin.customize.theme.check_for_updates"));

    assert.verifySteps(['{"remote_check":true}']);
    assert
      .dom(".status-message")
      .includesText(i18n("admin.customize.theme.commits_behind", { count: 2 }));
    assert.dom(button("admin.customize.theme.update_to_latest")).exists();
  });

  // parity: themes.show.update
  test("updating to the latest version", async function (assert) {
    stepSaves(assert, { remote_theme: gitRemote });

    await visitTheme({ remote_theme: { ...gitRemote, commits_behind: 2 } });
    await click(button("admin.customize.theme.update_to_latest"));

    assert.verifySteps(['{"remote_update":true}']);
    assert
      .dom(".status-message")
      .includesText(i18n("admin.customize.theme.up_to_date"));
  });

  // parity: themes.show.update.failed
  test("a failed update says why and can be tried again", async function (assert) {
    pretender.put("/admin/themes/7", failure);

    await visitTheme({ remote_theme: { ...gitRemote, commits_behind: 2 } });
    await click(button("admin.customize.theme.update_to_latest"));

    assert.dom(".dialog-body").hasText(failureMessage);
    assert.dom(button("admin.customize.theme.update_to_latest")).exists();
  });

  // parity: themes.show.repo-unreachable
  test("shows why the repository could not be reached", async function (assert) {
    await visitTheme({
      remote_theme: { ...gitRemote, last_error_text: "Host not found" },
    });

    assert
      .dom(".error-message")
      .hasText(i18n("admin.customize.theme.repo_unreachable"));
    assert.dom(".raw-error").hasText("Host not found");
  });

  // parity: themes.show.change-source.ssh-key
  test("a new source over SSH comes with a key to grant access", async function (assert) {
    pretender.put("/admin/themes/7/source", ({ requestBody }) => {
      const { remote_url, public_key } = parsePostData(requestBody);
      assert.step(`${remote_url} ${public_key}`);
      return response({ theme });
    });

    await visitTheme({ remote_theme: gitRemote });
    await click(button("admin.customize.theme.change_source.button"));
    await fillIn(".repo-url", "git@example.com:sunset.git");
    assert.dom(".public-key-value").hasValue("publicKey");

    await click(
      ".admin-change-theme-source-modal .d-modal__footer .btn-primary"
    );
    assert.verifySteps(["git@example.com:sunset.git publicKey"]);
    assert.dom(".admin-change-theme-source-modal").doesNotExist();
  });

  // parity: themes.show.change-source.keep-key
  test("the existing SSH key is kept unless a new one is asked for", async function (assert) {
    await visitTheme({
      remote_theme: {
        ...gitRemote,
        remote_url: "git@example.com:sunset.git",
        has_private_key: true,
      },
    });
    await click(button("admin.customize.theme.change_source.button"));
    assert.dom(".existing-key-notice").exists();
    assert.dom(".public-key-value").doesNotExist();

    await click(".ssh-key-section .btn");
    assert.dom(".public-key-value").hasValue("publicKey");

    await click(".ssh-key-section .btn");
    assert.dom(".public-key-value").doesNotExist();
  });

  // parity: themes.show.change-source.failed
  test("a source that can't be used says why and keeps the modal open", async function (assert) {
    pretender.put("/admin/themes/7/source", failure);

    await visitTheme({ remote_theme: gitRemote });
    await click(button("admin.customize.theme.change_source.button"));
    await click(
      ".admin-change-theme-source-modal .d-modal__footer .btn-primary"
    );

    assert.dom(".dialog-body").hasText(failureMessage);
    assert.dom(".admin-change-theme-source-modal").exists();
  });

  // parity: themes.show.rename
  test("renaming, and cancelling a rename", async function (assert) {
    stepSaves(assert);

    await visitTheme();
    await click(".title-button");
    await fillIn(".container-edit-title input", "Sunrise");
    await click(".container-edit-title .cancel-edit");
    assert.dom(".title-button").hasText("Sunset");

    await click(".title-button");
    await fillIn(".container-edit-title input", "Sunrise");
    await click(".container-edit-title .submit-edit");
    assert.dom(".title-button").hasText("Sunrise");
    assert.verifySteps(['{"name":"Sunrise"}']);
  });

  // parity: themes.show.set-default
  test("making it the default theme, which can't be deleted", async function (assert) {
    stepSaves(assert);

    await visitTheme();
    assert.dom(".theme-controls .delete").exists();

    const setting = checkbox("admin.customize.theme.is_default");
    await click(setting.querySelector("input"));
    await click(setting.querySelector(".submit-edit"));

    assert.verifySteps(['{"default":true}']);
    assert.dom(".theme-controls .delete").doesNotExist();
  });

  // parity: themes.show.user-selectable
  test("letting users select it", async function (assert) {
    stepSaves(assert);

    await visitTheme();
    const setting = checkbox("admin.customize.theme.user_selectable");
    await click(setting.querySelector("input"));
    await click(setting.querySelector(".submit-edit"));

    assert.verifySteps(['{"user_selectable":true}']);
    assert.dom(".submit-edit", setting).doesNotExist();
  });

  // parity: themes.show.auto-update
  test("turning off automatic updates", async function (assert) {
    stepSaves(assert);

    await visitTheme({ remote_theme: gitRemote, auto_update: true });
    const setting = checkbox("admin.customize.theme.auto_update");
    await click(setting.querySelector("input"));
    await click(setting.querySelector(".submit-edit"));

    assert.verifySteps(['{"auto_update":false}']);
    assert.dom(".submit-edit", setting).doesNotExist();
  });

  // parity: themes.show.color-palettes.cancel
  test("cancelling a palette change goes back to the saved one", async function (assert) {
    await visitTheme(
      { color_scheme_id: 1, dark_color_scheme_id: 1 },
      {
        extras: {
          color_schemes: [
            { id: 1, name: "Morning" },
            { id: 2, name: "Night" },
          ],
        },
      }
    );

    for (const mode of ["light", "dark"]) {
      const palette = selectKit(
        `.theme-settings__${mode}-color-scheme .color-palette-picker`
      );
      await palette.expand();
      await palette.selectRowByValue(2);
      await click(`.cancel-${mode}-edit`);
      assert.strictEqual(palette.header().value(), "1", mode);
    }
  });

  // parity: themes.show.color-palettes.own-only
  test("a theme limited to its own palettes offers only those", async function (assert) {
    await visitTheme(
      { only_theme_color_schemes: true, color_scheme_id: 1 },
      {
        extras: {
          color_schemes: [
            { id: 1, name: "Sunset light", theme_id: 7 },
            { id: 2, name: "Sunset pale", theme_id: 7 },
            { id: 3, name: "Another theme's" },
          ],
        },
      }
    );

    const palette = selectKit(
      ".theme-settings__light-color-scheme .color-palette-picker"
    );
    await palette.expand();
    assert.true(palette.rowByValue(2).exists());
    assert.false(palette.rowByValue(3).exists());
  });

  // parity: themes.show.uploads.add
  test("adding an upload", async function (assert) {
    pretender.post("/admin/themes/upload_asset", () =>
      response({ upload_id: 12 })
    );
    pretender.put("/admin/themes/7", ({ requestBody }) => {
      const [{ name, upload_id }] = JSON.parse(requestBody).theme.theme_fields;
      assert.step(`${name} ${upload_id}`);
      return response({ theme });
    });

    await visitTheme();
    await click(".btn.upload");
    await triggerEvent("#file-input", "change", {
      files: [createFile("logo.png")],
    });
    assert
      .dom("#theme-variable-name")
      .hasValue("logo", "suggests a name from the file");

    await click(".add-upload-modal .btn-primary");
    assert.verifySteps(["logo 12"]);
    assert.dom(".add-upload-modal").doesNotExist();
  });

  // parity: themes.show.uploads.name
  test("an upload needs a valid name nothing else uses", async function (assert) {
    await visitTheme({
      theme_fields: [
        { target: "common", name: "logo", type_id: 2, filename: "logo.png" },
      ],
    });
    await click(".btn.upload");
    await triggerEvent("#file-input", "change", {
      files: [createFile("logo.png")],
    });
    assert
      .dom(".add-upload-modal .alert-error")
      .hasText(
        i18n("admin.customize.theme.variable_name_error.must_be_unique")
      );

    await fillIn("#theme-variable-name", "2 logos");
    assert
      .dom(".add-upload-modal .alert-error")
      .hasText(
        i18n("admin.customize.theme.variable_name_error.invalid_syntax")
      );
    assert.dom(".add-upload-modal .btn-primary").isDisabled();
  });

  // parity: themes.show.uploads.failed
  test("a failed upload says why and keeps the modal open", async function (assert) {
    pretender.post("/admin/themes/upload_asset", failure);

    await visitTheme();
    await click(".btn.upload");
    await triggerEvent("#file-input", "change", {
      files: [createFile("logo.png")],
    });
    await click(".add-upload-modal .btn-primary");

    assert.dom(".add-upload-modal .alert").hasText(failureMessage);
  });

  // parity: themes.show.uploads.remove
  test("removing an upload asks first", async function (assert) {
    pretender.put("/admin/themes/7", ({ requestBody }) => {
      const [{ name, upload_id }] = JSON.parse(requestBody).theme.theme_fields;
      assert.step(`${name} ${upload_id}`);
      return response({ theme: { ...theme, theme_fields: [] } });
    });

    await visitTheme({
      theme_fields: [
        {
          target: "common",
          name: "logo",
          type_id: 2,
          upload_id: 12,
          filename: "logo.png",
        },
      ],
    });
    await click(".removable-list .cancel-edit");
    assert
      .dom("#dialog-title")
      .hasText(i18n("admin.customize.theme.delete_upload_confirm"));

    await click(".dialog-footer .btn-danger");
    assert.verifySteps(["logo null"]);
    assert.dom(".removable-list").doesNotExist();
  });

  // parity: themes.show.custom-sections
  test("lists the code that was customized", async function (assert) {
    await visitTheme({
      theme_fields: [
        { target: "common", name: "scss", type_id: 1, value: "a {}" },
        { target: "mobile", name: "header", type_id: 0, value: "<p></p>" },
      ],
    });

    assert.deepEqual(
      findAll(".control-unit li").map((item) => item.textContent.trim()),
      ["Common: CSS", "Mobile: Before Header"]
    );
  });

  // parity: themes.settings.editor
  test("editing all settings as text saves the changed ones", async function (assert) {
    pretender.put("/admin/themes/7/setting", ({ requestBody }) => {
      const { name, value } = parsePostData(requestBody);
      assert.step(`${name} ${value}`);
      return response({ [name]: value });
    });

    await visitTheme({
      settings: [
        { setting: "color", type: "string", value: "red", default: "red" },
        { setting: "size", type: "string", value: "big", default: "big" },
      ],
    });
    await click(button("admin.customize.theme.settings_editor"));
    await fillInCodeEditor(
      ".settings-editor .code-editor",
      JSON.stringify([
        { setting: "color", value: "blue" },
        { setting: "size", value: "big" },
      ])
    );
    await click(".settings-editor .save");

    assert.verifySteps(["color blue"]);
    assert.dom(".settings-editor").doesNotExist();
  });

  // parity: themes.show.convert
  test("converting to a component asks first and names what it's taken off", async function (assert) {
    stepSaves(assert);

    await visitTheme(
      { child_themes: [{ id: 8 }] },
      { others: [{ id: 8, name: "Clouds", component: true }] }
    );
    await click(button("admin.customize.theme.convert"));
    assert.dom(".dialog-body").hasText(
      i18n("admin.customize.theme.convert_theme_alert", {
        relatives: "Clouds",
      })
    );
    await click(".dialog-footer .btn-default");
    assert.verifySteps([], "nothing is saved without confirmation");

    await click(button("admin.customize.theme.convert"));
    await click(".dialog-footer .btn-primary");
    assert.verifySteps(['{"component":true}']);
    assert.dom(".parent-themes-setting").exists();
  });

  // parity: themes.components.show.toggle
  test("disabling a component, and enabling it from the warning", async function (assert) {
    stepSaves(assert);

    await visitTheme({ component: true });
    await click(button("admin.customize.theme.disable"));
    assert
      .dom(".alert-error")
      .includesText(i18n("admin.customize.theme.disabled"));

    await click(".alert-error .btn");
    assert.dom(".alert-error").doesNotExist();
    assert.verifySteps(['{"enabled":false}', '{"enabled":true}']);
  });

  // parity: themes.show.export.failed
  test("says so when an export fails in the installed app", async function (assert) {
    sinon.stub(capabilities, "isPwa").value(true);
    pretender.get("/admin/customize/themes/7/export", () => response(500, {}));

    await visitTheme();
    await click(".theme-controls .export");
    await waitFor(".dialog-body");

    assert.dom(".dialog-body").hasText(i18n("generic_error"));
  });

  // parity: themes.install.placeholder.delete
  test("deleting a theme whose installation never finished", async function (assert) {
    pretender.delete("/admin/themes/7", () => {
      assert.step("deleted");
      return response(204, "");
    });

    await visitTheme({ remote_theme: { ...gitRemote, placeholder: true } });
    await click(button("admin.customize.delete"));
    assert
      .dom(".dialog-body")
      .hasText(
        i18n("admin.customize.delete_confirm", { theme_name: "Sunset" })
      );

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["deleted"]);
    assert.strictEqual(currentURL(), "/admin/config/customize/themes");
  });

  // parity: themes.edit.unsaved-changes
  test("leaving the code editor with unsaved changes asks first", async function (assert) {
    await visitTheme({}, { path: "/common/scss/edit" });
    await fillInCodeEditor(".theme-editor__code", "a { color: red; }");
    await click(".editor-back-button");

    assert
      .dom(".dialog-body")
      .hasText(i18n("admin.customize.theme.unsaved_changes_alert"));
    await click(".dialog-footer .btn-default");
    assert.strictEqual(
      currentURL(),
      "/admin/customize/themes/7/common/scss/edit"
    );

    await click(".editor-back-button");
    await click(".dialog-footer .btn-danger");
    assert.strictEqual(currentURL(), "/admin/customize/themes/7");
  });

  // parity: themes.edit.maximize
  test("the code editor can fill the screen", async function (assert) {
    await visitTheme({}, { path: "/common/scss/edit" });

    await click(".theme-editor-maximize");
    assert.dom(".current-style").hasClass("maximized");

    await click(".theme-editor-maximize");
    assert.dom(".current-style").doesNotHaveClass("maximized");
  });

  // parity: themes.edit.git
  test("a theme from Git has no code editor", async function (assert) {
    await visitTheme(
      { remote_theme: gitRemote },
      { path: "/common/scss/edit" }
    );
    assert.strictEqual(currentURL(), "/admin/config/customize/themes");
  });

  // parity: themes.show.missing
  test("a theme that doesn't exist leads to the list", async function (assert) {
    await visitTheme({ id: 8 });
    assert.strictEqual(currentURL(), "/admin/config/customize/themes");
  });
});
