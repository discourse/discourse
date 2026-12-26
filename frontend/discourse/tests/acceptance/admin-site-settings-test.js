import {
  click,
  currentURL,
  fillIn,
  select,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import siteSettingFixture from "discourse/tests/fixtures/site-settings";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const GROUP = ".admin-all-settings__group";

acceptance("Admin - All settings", function (needs) {
  let updatedTitle;

  needs.user();
  needs.pretender((server, helper) => {
    server.put("/admin/site_settings/title", (body) => {
      updatedTitle = body.requestBody.split("=")[1];
      return helper.response({ success: "OK" });
    });
    server.get("/admin/site_settings.json", () => {
      const fixtures = siteSettingFixture["/admin/site_settings"].site_settings;
      const titleSetting = { ...fixtures[0] };

      if (updatedTitle) {
        titleSetting.value = updatedTitle;
      }
      const response = {
        site_settings: [titleSetting, ...fixtures.slice(1)],
      };
      return helper.response(response);
    });
  });
  needs.hooks.beforeEach(() => {
    updatedTitle = null;
  });

  test("upload site setting", async function (assert) {
    await visit("/admin/all-settings?filter=logo");

    assert
      .dom(".row.setting.upload .file-uploader")
      .exists("file uploader is present");

    assert.dom(".row.setting.upload .undo").exists("undo button is present");
  });

  test("links to staff action log", async function (assert) {
    pretender.get("/admin/site_settings.json", () => [
      200,
      { "Content-Type": "application/json" },
      JSON.stringify({
        site_settings: [
          {
            setting: "title",
            humanized_name: "Title",
            description: "The name of this site.",
            default: "",
            value: "My site",
            category: "required",
            type: "string",
            has_history: true,
          },
        ],
      }),
    ]);

    await visit("/admin/all-settings?filter=title");

    assert
      .dom(".row.setting .staff-action-log-link")
      .hasAttribute(
        "href",
        "/admin/logs/staff_action_logs?filters=%7B%22subject%22%3A%22title%22%2C%22action_name%22%3A%22change_site_setting%22%7D&force_refresh=true",
        "it links to the staff action log"
      );
  });

  test("changing value updates dirty state", async function (assert) {
    await visit("/admin/all-settings");
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      " title "
    );
    assert
      .dom(".row.setting")
      .exists({ count: 1 }, "filter returns 1 site setting");
    assert
      .dom(".row.setting.overridden")
      .doesNotExist("setting isn't overridden");

    await fillIn(".form-kit__control-input", "Test");
    await click(".setting-controls .btn-danger");
    assert
      .dom(".row.setting.overridden")
      .doesNotExist("canceling doesn't mark setting as overridden");

    await fillIn(".form-kit__control-input", "Test");
    await click(".setting-controls .btn-success");
    assert
      .dom(".row.setting.overridden")
      .exists("saving marks setting as overridden");

    await click("button.undo");
    assert
      .dom(".row.setting.overridden")
      .doesNotExist("setting isn't marked as overridden after undo");

    await click(".setting-controls .btn-danger");
    assert
      .dom(".row.setting.overridden")
      .exists("setting is marked as overridden after cancel");

    await click("button.undo");
    await click(".setting-controls .btn-success");
    assert
      .dom(".row.setting.overridden")
      .doesNotExist("setting isn't marked as overridden after undo");
  });

  test("filtering overridden settings", async function (assert) {
    await visit("/admin/all-settings");
    await select(".d-filter-controls__dropdown", "overridden");
    assert.dom(".row.setting").exists({ count: 2 });
  });

  // parity: all-settings.depends-on-url
  test("shows the settings that depend on the one in the URL", async function (assert) {
    const setting = (name, extra = {}) => ({
      setting: name,
      description: name,
      default: "",
      value: "",
      category: "required",
      type: "string",
      ...extra,
    });
    pretender.get("/admin/site_settings.json", () => [
      200,
      { "Content-Type": "application/json" },
      JSON.stringify({
        site_settings: [
          setting("parent_setting"),
          setting("child_setting", { depends_on: ["parent_setting"] }),
          setting("other_setting"),
        ],
      }),
    ]);

    await visit("/admin/site_settings?dependsOn=parent_setting");

    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasAttribute("data-setting", "child_setting");
  });

  test("filter settings by plugin name", async function (assert) {
    await visit("/admin/all-settings");

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "plugin:discourse-logo"
    );
    assert.dom(".row.setting").exists({ count: 1 });

    // inexistent plugin
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "plugin:discourse-plugin"
    );
    assert.dom(".row.setting").exists({ count: 0 });
  });

  test("renders inline dependent site settings under their parent setting", async function (assert) {
    pretender.get("/admin/site_settings.json", () => {
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({
          site_settings: [
            {
              setting: "highlight_scope",
              humanized_name: "Highlight scope",
              description: "Choose a scope.",
              default: "include",
              value: "include",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
            },
            {
              setting: "highlight_categories",
              humanized_name: "Highlight categories",
              description: "Choose categories.",
              default: "default",
              value: "",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
              depends_on: ["highlight_scope"],
              depends_on_humanized_names: ["Highlight scope"],
              depends_on_values: {
                highlight_scope: ["include", "exclude"],
              },
              depends_behavior: "hidden",
              dependent_setting_display: "inline",
            },
          ],
        }),
      ];
    });

    await visit("/admin/all-settings?filter=highlight");

    assert
      .dom(
        '[data-setting="highlight_scope"] [data-setting="highlight_categories"]'
      )
      .exists("dependent setting is rendered inside its parent setting");
    assert
      .dom(`${GROUP} > [data-setting="highlight_categories"]`)
      .doesNotExist(
        "dependent setting is not rendered as a separate top-level row"
      );
    assert
      .dom(
        '[data-setting="highlight_scope"] [data-setting="highlight_categories"] .setting-controls'
      )
      .doesNotExist("dependent setting does not render its own controls");
    assert
      .dom(
        '[data-setting="highlight_scope"] .form-kit__actions .setting-controls .setting-controls__undo'
      )
      .exists("parent setting renders controls for an overridden dependent");

    await click(
      '[data-setting="highlight_scope"] .form-kit__actions .setting-controls .setting-controls__undo'
    );

    assert
      .dom('[data-setting="highlight_categories"] .form-kit__control-input')
      .hasValue("default", "parent controls reset the dependent setting");
    assert
      .dom(".setting-depends-on-notice")
      .doesNotExist("the parent already shows the dependency");
  });

  test("filtering by an inline dependent site setting shows its parent setting", async function (assert) {
    pretender.get("/admin/site_settings.json", () => {
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({
          site_settings: [
            {
              setting: "highlight_scope",
              humanized_name: "Highlight scope",
              description: "Choose a scope.",
              default: "include",
              value: "include",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
            },
            {
              setting: "highlight_categories",
              humanized_name: "Highlight categories",
              description: "Choose categories.",
              default: "",
              value: "",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
              depends_on: ["highlight_scope"],
              depends_on_humanized_names: ["Highlight scope"],
              depends_on_values: {
                highlight_scope: ["include", "exclude"],
              },
              depends_behavior: "hidden",
              dependent_setting_display: "inline",
            },
          ],
        }),
      ];
    });

    await visit("/admin/all-settings");
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "highlight_categories"
    );

    assert
      .dom(`${GROUP} > [data-setting="highlight_scope"]`)
      .exists("the parent setting is rendered as the top-level row");
    assert
      .dom(
        '[data-setting="highlight_scope"] [data-setting="highlight_categories"]'
      )
      .exists("the matched dependent setting is rendered inline");
    assert
      .dom(`${GROUP} > [data-setting="highlight_categories"]`)
      .doesNotExist("the dependent setting is not rendered as its own row");
  });

  test("inline dependent site settings use their parent setting controls", async function (assert) {
    const updatedSettings = [];

    pretender.get("/admin/site_settings.json", () => {
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({
          site_settings: [
            {
              setting: "highlight_scope",
              humanized_name: "Highlight scope",
              description: "Choose a scope.",
              default: "public",
              value: "public",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
            },
            {
              setting: "highlight_categories",
              humanized_name: "Highlight categories",
              description: "Choose categories.",
              default: "",
              value: "",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
              depends_on: ["highlight_scope"],
              depends_on_values: {
                highlight_scope: ["include", "exclude"],
              },
              depends_behavior: "hidden",
              dependent_setting_display: "inline",
            },
            {
              setting: "unrelated_setting",
              humanized_name: "Unrelated setting",
              description: "Choose something else.",
              default: "",
              value: "",
              category: "required",
              preview: null,
              secret: false,
              type: "string",
            },
          ],
        }),
      ];
    });
    pretender.put("/admin/site_settings/bulk_update.json", (request) => {
      updatedSettings.push("bulk_update");
      const params = new URLSearchParams(request.requestBody);

      assert.strictEqual(
        params.get("settings[highlight_scope][value]"),
        "include",
        "saves the parent scope value"
      );
      assert.strictEqual(
        params.get("settings[highlight_categories][value]"),
        "selected categories",
        "saves the inline dependent value"
      );
      assert.false(
        params.has("settings[unrelated_setting][value]"),
        "does not save unrelated dirty settings"
      );

      return [204, {}, ""];
    });
    pretender.put("/admin/site_settings/unrelated_setting", () => {
      updatedSettings.push("unrelated_setting");
      return [204, {}, ""];
    });

    await visit("/admin/all-settings?filter=category:required");

    await fillIn(
      '[data-setting="highlight_scope"] .form-kit__control-input',
      "include"
    );
    await fillIn(
      '[data-setting="highlight_categories"] .form-kit__control-input',
      "selected categories"
    );
    await fillIn(
      '[data-setting="unrelated_setting"] .form-kit__control-input',
      "do not save me"
    );

    await click(
      '[data-setting="highlight_scope"] .form-kit__actions .setting-controls .btn-success'
    );

    assert.deepEqual(
      updatedSettings,
      ["bulk_update"],
      "only the inline group is saved"
    );
  });

  test("filters * and ? for domain lists", async (assert) => {
    pretender.put("/admin/site_settings/blocked_onebox_domains", () => [200]);

    await visit("/admin/all-settings");
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "domains"
    );

    await click(".select-kit-header.multi-select-header");

    await fillIn(".select-kit-filter input", "cat.?.domain");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    await fillIn(".select-kit-filter input", "*.domain");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    await fillIn(".select-kit-filter input", "proper.com");
    await triggerKeyEvent(".select-kit-filter input", "keydown", "Enter");

    await click(".setting-controls .btn-success");

    assert.strictEqual(
      pretender.handledRequests.find((request) => request.method === "PUT")
        .requestBody,
      "blocked_onebox_domains=proper.com"
    );
  });

  test("can perform fuzzy search", async function (assert) {
    await visit("/admin/all-settings");

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "top_menu"
    );
    assert.dom(".row.setting").exists({ count: 1 });

    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "tmenu"
    );
    assert.dom(".row.setting").exists({ count: 1 });

    // ensures fuzzy search limiter is in place
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "obo"
    );
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/onebox/);

    // ensures fuzzy search limiter doesn't limit too much
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "blocked_onebox_domains"
    );
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/onebox/);

    // ensures keyword search is working
    await fillIn(
      ".admin-site-settings-filter-controls .d-filter-controls__input",
      "blah"
    );
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/username/);
  });
});

acceptance("Admin - Site settings redirect", function (needs) {
  needs.user();

  test("today's site settings URLs open All settings", async function (assert) {
    await visit("/admin/site_settings");
    assert.strictEqual(currentURL(), "/admin/all-settings");

    await visit("/admin/site_settings/category/required");
    assert.strictEqual(
      currentURL(),
      "/admin/all-settings?filter=category%3Arequired",
      "the category becomes a filter word"
    );

    await visit("/admin/site_settings/category/plugins?filter=chat_enabled");
    assert.strictEqual(
      currentURL(),
      "/admin/all-settings?filter=chat_enabled",
      "a filter is carried, without the category"
    );

    await visit("/admin/site_settings?dependsOn=chat_enabled");
    assert.strictEqual(
      currentURL(),
      "/admin/all-settings?filter=depends_on%3Achat_enabled"
    );

    await this.owner
      .lookup("service:router")
      .transitionTo("adminSiteSettingsCategory", "branding", {
        queryParams: { filter: "logo" },
      })
      .followRedirects();
    await settled();
    assert.strictEqual(
      currentURL(),
      "/admin/all-settings?filter=logo",
      "links by route name redirect too"
    );
  });
});
