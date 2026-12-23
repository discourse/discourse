import {
  blur,
  click,
  currentURL,
  fillIn,
  find,
  focus,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import loadAccessibleName from "discourse/lib/load-accessible-name";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - Site Texts", function (needs) {
  needs.user();
  needs.settings({
    available_locales: [{ name: "English", value: "en" }],
    default_locale: "en",
  });

  // parity: site-texts.search.key
  test("search for a key", async function (assert) {
    await visit("/admin/customize/site_texts");

    await fillIn(".site-text-search", "Test");

    assert.strictEqual(currentURL(), "/admin/customize/site_texts?q=Test");
    assert.dom(".site-text").exists();
    assert.dom(".site-text:not(.overridden)").exists();
    assert.dom(".site-text.overridden").exists();

    await click(".d-filter-controls__toggle-filters");

    // Only show overridden
    await click(".search-area .filter-options #toggle-overridden");
    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts?overridden=true&q=Test"
    );

    assert.dom(".site-text:not(.overridden)").doesNotExist();
    assert.dom(".site-text.overridden").exists();
    await click(".search-area .filter-options #toggle-overridden");

    // Only show outdated
    await click(".search-area .filter-options #toggle-outdated");
    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts?outdated=true&q=Test"
    );
  });

  // parity: site-texts.edit.breadcrumbs
  test("the editor shows one breadcrumb trail", async function (assert) {
    await visit("/admin/customize/site_texts/site.test?locale=en");

    assert.dom(".d-breadcrumbs").exists({ count: 1 });
    assert.deepEqual(
      [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
        item.textContent.trim()
      ),
      [i18n("admin_title"), i18n("admin.config.site_texts.title")]
    );
  });

  // parity: site-texts.edit-revert
  test("edit and revert a site text by key", async function (assert) {
    await visit("/admin/customize/site_texts/site.test?locale=en");

    assert.dom(".edit-site-text__key").hasText("site.test");
    assert.dom(".saved").doesNotExist();
    assert.dom(".revert-site-text").doesNotExist();

    // Change the value
    await fillIn(".site-text-value", "New Test Value");
    await click(".save-changes");

    assert.dom(".saved").exists();
    assert.dom(".revert-site-text").exists();

    // Revert the changes
    await click(".revert-site-text");

    assert.dom("#dialog-holder .dialog-content").exists();

    await click("#dialog-holder .btn-primary");

    assert.dom(".saved").doesNotExist();
    assert.dom(".revert-site-text").doesNotExist();
  });

  // parity: site-texts.edit.preview
  test("keeps preview tabs above the text and Edit beside it", async function (assert) {
    pretender.get("/admin/customize/site_texts", () =>
      response({
        site_texts: [
          {
            id: "sample.customized",
            value: "Default text",
            override_value: "Custom text 猫",
            preview_default: "Default text",
            overridden: true,
            status: "up_to_date",
          },
        ],
        extras: {},
      })
    );

    await visit("/admin/customize/site_texts");

    assert
      .dom(".site-text__header .site-text-id")
      .hasText("sample.customized", "the key is in the header");
    assert
      .dom('.site-text__header [role="tablist"]')
      .exists("the tabs are in the header");
    function assertPreviewAlignment() {
      const header = find(".site-text__header").getBoundingClientRect();
      const preview = find(".site-text-value").getBoundingClientRect();
      const edit = find(".site-text-edit").getBoundingClientRect();

      assert.true(
        Math.abs(header.right - preview.right) < 1,
        "the header ends at the text box edge, not the Edit column"
      );
      assert.true(
        Math.abs(edit.top - preview.top) < 1,
        "Edit aligns with the top of the text box"
      );
    }

    assertPreviewAlignment();
    assert
      .dom(".site-text-value")
      .hasText("Custom text 猫", "the customized text is shown first");

    await click('.site-text [role="tab"]:last-child');

    assert
      .dom(".site-text-value")
      .hasText("Default text", "the default text replaces the customized text");
    assertPreviewAlignment();

    await click(".site-text-edit");

    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts/sample.customized?locale=en",
      "Edit opens the same string"
    );
  });

  // parity: site-texts.edit.save-disabled
  test("save button disabled state", async function (assert) {
    await visit("/admin/customize/site_texts");

    await click('[data-site-text-id="site.test"] .site-text-edit');

    await click(".go-back");

    await click('[data-site-text-id="site.overridden"] .site-text-edit');
    assert.dom(".save-changes").hasAttribute("disabled");

    await fillIn(".site-text-value", "Some new value");
    assert.dom(".save-changes").doesNotHaveAttribute("disabled");
  });
});

acceptance("Admin - Site Texts - baseline", function (needs) {
  needs.user();
  needs.settings({
    available_locales: [{ name: "English", value: "en" }],
    default_locale: "en",
  });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/site_texts", (request) => {
      let texts = [
        {
          id: "sample.outdated",
          value: "Old custom text",
          status: "outdated",
          overridden: true,
        },
        {
          id: "sample.invalid",
          value: "Invalid %{unknown}",
          status: "invalid_interpolation_keys",
          overridden: true,
        },
        {
          id: "sample.default",
          value: "Default text",
          status: "up_to_date",
          overridden: false,
        },
      ];
      if (request.queryParams.overridden === "true") {
        texts = texts.filter((text) => text.overridden);
      }
      return helper.response({ site_texts: texts, extras: {} });
    });
  });

  // parity: site-texts.edit.insert-placeholder
  test("clicking a placeholder puts it where the cursor is", async function (assert) {
    pretender.get("/admin/customize/site_texts/sample.greeting", () =>
      response({
        site_text: {
          id: "sample.greeting",
          value: "Hello, welcome",
          status: "up_to_date",
          interpolation_keys: ["username"],
        },
      })
    );

    await visit("/admin/customize/site_texts/sample.greeting?locale=en");
    const textarea = find("textarea.site-text-value");
    await focus(textarea);
    textarea.setSelectionRange(5, 5);
    await blur(textarea);
    await click("button.interpolation-keys__pill");

    assert.dom(textarea).hasValue("Hello%{username}, welcome");
    assert.dom(".save-changes").isEnabled();
  });

  // parity: site-texts.edit.theme-placeholders
  test("theme locale-file runtime arguments do not show invalid placeholder warnings", async function (assert) {
    const id = "js.theme_translations.7.greeting";
    pretender.get(`/admin/customize/site_texts/${id}`, () =>
      response({
        site_text: {
          id,
          value: "Welcome %{name}",
          status: "up_to_date",
          overridden: true,
          default_text: "Welcome",
          interpolation_keys: null,
        },
      })
    );

    await visit(`/admin/customize/site_texts/${id}?locale=en`);
    await fillIn(".site-text-value", "Hello %{name}");

    assert.dom(".interpolation-keys").doesNotExist();
    assert.dom(".save-changes").isEnabled();
  });

  // parity: site-texts.edit.outdated-dismiss
  test("acknowledging an unknown baseline preserves the customized text", async function (assert) {
    pretender.get("/admin/customize/site_texts/sample.legacy", () =>
      response({
        site_text: {
          id: "sample.legacy",
          value: "Custom text",
          status: "unknown",
          overridden: true,
          default_text: "Original text",
          interpolation_keys: [],
        },
      })
    );
    pretender.put(
      "/admin/customize/site_texts/sample.legacy/dismiss_outdated",
      () => response({})
    );
    await visit("/admin/customize/site_texts/sample.legacy?locale=en");
    assert.dom(".edit-site-text__unknown").exists();
    assert.dom(".edit-site-text__default p").hasText("Original text");
    await click(".edit-site-text__unknown button");
    assert.dom(".edit-site-text__unknown").doesNotExist();
    assert.dom(".site-text-value").hasValue("Custom text");
  });

  // parity: site-texts.edit.revert-invalid
  test("reverting invalid text clears its warning and restores the default preview", async function (assert) {
    const siteText = {
      id: "sample.invalid",
      value: "Invalid %{unknown}",
      status: "invalid_interpolation_keys",
      overridden: true,
      can_revert: true,
      new_default: "Original text",
      interpolation_keys: [],
    };
    pretender.get("/admin/customize/site_texts/sample.invalid", () =>
      response({ site_text: siteText })
    );
    pretender.delete("/admin/customize/site_texts/sample.invalid", () =>
      response({
        site_text: {
          ...siteText,
          value: "Original text",
          status: "up_to_date",
          overridden: false,
          can_revert: false,
          new_default: null,
        },
      })
    );
    await visit("/admin/customize/site_texts/sample.invalid?locale=en");
    assert
      .dom('.edit-site-text .outdated[role="status"]')
      .exists("invalid text displays a warning");
    await click(".revert-site-text");
    await click("#dialog-holder .btn-primary");
    assert
      .dom('.edit-site-text .outdated[role="status"]')
      .doesNotExist("reverting clears the warning");
    assert
      .dom(".edit-site-text__default p")
      .hasText("Original text", "the default preview remains available");
    assert
      .dom(".site-text-value")
      .hasValue("Original text", "the editor uses the default");
  });

  // parity: site-texts.filter.reset-hidden
  test("can reset an active filter hidden for the selected language", async function (assert) {
    await visit("/admin/customize/site_texts?q=sample&untranslated=true");
    assert
      .dom("#toggle-untranslated")
      .doesNotExist("English has no untranslated checkbox");
    assert
      .dom(".d-filter-controls__toggle-filters")
      .hasText("Filters (1)", "the active query filter is counted");
    await click(".site-texts__reset-filters");
    assert.false(
      currentURL().includes("untranslated=true"),
      "reset removes the hidden filter"
    );
    assert
      .dom(".site-text-search")
      .hasValue("sample", "reset preserves search");
  });

  // parity: site-texts.filter.combined
  test("shows distinct statuses and preserves combined filters when resetting", async function (assert) {
    await visit("/admin/customize/site_texts?q=sample");
    assert
      .dom('[data-site-text-id="sample.outdated"] .site-text__status')
      .hasText("Outdated", "outdated status is explicit");
    assert
      .dom('[data-site-text-id="sample.invalid"] .site-text__status')
      .hasText("Invalid", "invalid status is explicit");
    assert.dom("#toggle-overridden").doesNotExist("filters start collapsed");
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-overridden");
    await click("#toggle-outdated");
    assert.dom("#toggle-overridden").isChecked("overridden remains selected");
    assert.dom("#toggle-outdated").isChecked("outdated can be combined");
    assert.true(
      currentURL().includes("overridden=true"),
      "overridden is stored in the URL"
    );
    assert.true(
      currentURL().includes("outdated=true"),
      "outdated is stored in the URL"
    );
    await click(".site-texts__reset-filters");
    assert.dom("#toggle-overridden").isNotChecked("overridden is reset");
    assert.dom("#toggle-outdated").isNotChecked("outdated is reset");
    assert
      .dom(".site-text-search")
      .hasValue("sample", "reset preserves search");
    assert.dom(".site-text").exists({ count: 3 }, "reset restores all rows");
  });
});

acceptance("Admin - Site Texts | new select controls", function (needs) {
  needs.user();
  needs.settings({
    enable_new_select_controls: true,
    default_locale: "en",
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

  test("searches the texts of the language picked", async function (assert) {
    await visit("/admin/customize/site_texts?q=Test");
    const select = dSelect(".locale-search");

    assert
      .dom(select.combobox())
      .hasAria("labelledby", "site-text-language-label");
    assert.dSelect(".locale-search").hasValue("en");

    await select.open();

    assert
      .dom(".d-select-locale__native", select.optionElement("fr"))
      .hasText("Français");

    await select.select("fr");

    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts?locale=fr&q=Test"
    );
  });

  test("searches the texts of the theme picked", async function (assert) {
    const requested = [];
    pretender.get("/admin/customize/site_texts", (request) => {
      requested.push(request.queryParams.theme_id);
      return response({
        site_texts: [],
        extras: {
          themes: [
            { id: 7, name: "Midnight", enabled: true },
            { id: 12, name: "Midnight", enabled: false },
          ],
        },
      });
    });

    await visit("/admin/customize/site_texts?q=Test");
    await click(".d-filter-controls__toggle-filters");

    const select = dSelect(".theme-search");
    assert
      .dom(select.combobox())
      .hasAria("labelledby", "site-text-theme-label");
    assert
      .dSelect(".theme-search")
      .hasLabel(i18n("admin.site_text.all_themes"));

    await select.open();
    assert
      .dom(select.optionElement(""))
      .hasText(i18n("admin.site_text.all_themes"), "the none row has no id");
    assert
      .dom(".site-text-theme-option__disabled", select.optionElement(7))
      .doesNotExist("an enabled theme has no badge");
    assert
      .dom(".site-text-theme-option__disabled", select.optionElement(12))
      .hasText(i18n("admin.site_text.theme_disabled"));
    assert
      .dom(".site-text-theme-option__id", select.optionElement(12))
      .hasText("#12");

    const accessibleName = await loadAccessibleName();
    assert.strictEqual(
      accessibleName(select.optionElement(12)),
      "Midnight Disabled ID 12",
      "a screen reader hears what the number is"
    );

    await select.select(12);
    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts?q=Test&theme_id=12"
    );
    assert.strictEqual(requested.at(-1), "12");

    await select.selectNone();
    assert.strictEqual(currentURL(), "/admin/customize/site_texts?q=Test");

    await visit("/admin/customize/site_texts?theme_id=7");

    assert.dSelect(".theme-search").hasLabel("Midnight #7");
  });
});

acceptance("Admin - Site Texts - untranslated texts", function (needs) {
  needs.user();
  needs.settings({
    admin_allow_filter_untranslated_text: true,
    available_locales: [
      { name: "English", value: "en" },
      { name: "French", value: "fr" },
    ],
    default_locale: "en",
  });

  // parity: site-texts.filter.untranslated
  test("other languages than English can be filtered by untranslated texts", async function (assert) {
    const requests = [];
    pretender.get("/admin/customize/site_texts", (request) => {
      requests.push(request.queryParams);
      return response({ site_texts: [], extras: { locale: "fr" } });
    });

    await visit("/admin/customize/site_texts?locale=en");
    await click(".d-filter-controls__toggle-filters");
    assert.dom("#toggle-only-locale").exists();
    assert.dom("#toggle-untranslated").doesNotExist();

    await visit("/admin/customize/site_texts?locale=fr");
    await click("#toggle-untranslated");

    assert.true(currentURL().includes("untranslated=true"));
    assert.strictEqual(requests.at(-1).locale, "fr");
    assert.strictEqual(requests.at(-1).untranslated, "true");
  });

  // parity: site-texts.filter.only-selected-locale
  test("can show only texts translated in the selected language", async function (assert) {
    const requests = [];
    pretender.get("/admin/customize/site_texts", (request) => {
      requests.push(request.queryParams);
      return response({ site_texts: [], extras: { locale: "fr" } });
    });

    await visit("/admin/customize/site_texts?locale=fr");
    await click(".d-filter-controls__toggle-filters");
    await click("#toggle-only-locale");

    assert.true(currentURL().includes("onlySelectedLocale=true"));
    assert.strictEqual(requests.at(-1).only_selected_locale, "true");

    await visit(
      "/admin/customize/site_texts?locale=fr&onlySelectedLocale=true"
    );
    assert.dom("#toggle-only-locale").isChecked("a link keeps the filter on");
  });
});
