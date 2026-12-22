import {
  click,
  currentURL,
  fillIn,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import siteSettingFixture from "discourse/tests/fixtures/site-settings";
import pretender from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Site Settings", function (needs) {
  let updatedTitle;

  needs.user();
  needs.pretender((server, helper) => {
    server.put("/admin/site_settings/title", (body) => {
      updatedTitle = body.requestBody.split("=")[1];
      return helper.response({ success: "OK" });
    });
    server.get("/admin/site_settings", () => {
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

  // parity: all-settings.upload-site-setting
  test("upload site setting", async function (assert) {
    await visit("/admin/site_settings");

    assert
      .dom(".row.setting.upload .file-uploader")
      .exists("file uploader is present");

    assert.dom(".row.setting.upload .undo").exists("undo button is present");
  });

  // parity: all-settings.links-staff-action-log
  test("links to staff action log", async function (assert) {
    await visit("/admin/site_settings");

    assert
      .dom(".row.setting .setting-label h3 a")
      .hasAttribute(
        "href",
        "/admin/logs/staff_action_logs?filters=%7B%22subject%22%3A%22title%22%2C%22action_name%22%3A%22change_site_setting%22%7D&force_refresh=true",
        "it links to the staff action log"
      );
  });

  // parity: all-settings.changing-value-updates-dirty-state
  test("changing value updates dirty state", async function (assert) {
    await visit("/admin/site_settings");
    await fillIn("#setting-filter", " title ");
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

  // parity: all-settings.always-filtered-site-settings-if
  test("always shows filtered site settings if a filter is set", async function (assert) {
    await visit("/admin/site_settings");
    await fillIn("#setting-filter", "title");
    assert.dom(".row.setting").exists({ count: 1 });

    // navigate away to the "Dashboard" page
    await click(".sidebar-section-link-wrapper:nth-child(1) a");
    assert.dom(".row.setting").exists({ count: 0 });

    // navigate back to the "Settings" page, the title filter
    // has been removed from navigation
    await click(".sidebar-section-link-wrapper:nth-child(4) a");
    assert.dom(".row.setting").exists({ count: 6 });
  });

  // parity: all-settings.filtering-overridden-settings
  test("filtering overridden settings", async function (assert) {
    await visit("/admin/site_settings");
    assert.dom(".row.setting").exists({ count: 4 });

    await click(".toggle-overridden");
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
    pretender.get("/admin/site_settings", () => [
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

  // parity: all-settings.filter-settings-plugin-name
  test("filter settings by plugin name", async function (assert) {
    await visit("/admin/site_settings");

    await fillIn("#setting-filter", "plugin:discourse-logo");
    assert.dom(".row.setting").exists({ count: 1 });

    // inexistent plugin
    await fillIn("#setting-filter", "plugin:discourse-plugin");
    assert.dom(".row.setting").exists({ count: 0 });
  });

  // parity: all-settings.renders-inline-dependent-site-settings
  test("renders inline dependent site settings under their parent setting", async function (assert) {
    pretender.get("/admin/site_settings", () => {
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

    await visit("/admin/site_settings");

    assert
      .dom(
        '[data-setting="highlight_scope"] [data-setting="highlight_categories"]'
      )
      .exists("dependent setting is rendered inside its parent setting");
    assert
      .dom('section.settings > [data-setting="highlight_categories"]')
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
        '[data-setting="highlight_scope"] > .setting-controls .setting-controls__undo'
      )
      .exists("parent setting renders controls for an overridden dependent");

    await click(
      '[data-setting="highlight_scope"] > .setting-controls .setting-controls__undo'
    );

    assert
      .dom('[data-setting="highlight_categories"] .form-kit__control-input')
      .hasValue("default", "parent controls reset the dependent setting");
    assert
      .dom(".setting-depends-on-notice")
      .doesNotExist("the parent already shows the dependency");
  });

  // parity: all-settings.filtering-inline-dependent-site-setting
  test("filtering by an inline dependent site setting shows its parent setting", async function (assert) {
    pretender.get("/admin/site_settings", () => {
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

    await visit("/admin/site_settings?filter=highlight_categories");

    assert
      .dom('section.settings > [data-setting="highlight_scope"]')
      .exists("the parent setting is rendered as the top-level row");
    assert
      .dom(
        '[data-setting="highlight_scope"] [data-setting="highlight_categories"]'
      )
      .exists("the matched dependent setting is rendered inline");
    assert
      .dom('section.settings > [data-setting="highlight_categories"]')
      .doesNotExist("the dependent setting is not rendered as its own row");
  });

  // parity: all-settings.inline-dependent-site-settings-use
  test("inline dependent site settings use their parent setting controls", async function (assert) {
    const updatedSettings = [];

    pretender.get("/admin/site_settings", () => {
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

    await visit("/admin/site_settings");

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
      '[data-setting="highlight_scope"] > .setting-controls .btn-success'
    );

    assert.deepEqual(
      updatedSettings,
      ["bulk_update"],
      "only the inline group is saved"
    );
  });

  // parity: all-settings.category-name-preserved
  test("category name is preserved", async function (assert) {
    await visit("/admin/site_settings/category/basic?filter=menu");
    assert.strictEqual(
      currentURL(),
      "/admin/site_settings/category/basic?filter=menu"
    );
  });

  // parity: all-settings.labels-mcp-settings-category-client
  test("labels the MCP settings category and client policies", async function (assert) {
    pretender.get("/admin/site_settings", () => {
      return [
        200,
        { "Content-Type": "application/json" },
        JSON.stringify({
          site_settings: [
            {
              setting: "mcp_oauth_client_id_metadata_policy",
              humanized_name: "MCP OAuth Client ID metadata policy",
              description:
                "Choose how OAuth clients can register with this site. Users must still approve the access requested by each client.",
              default: "any_domain",
              value: "any_domain",
              category: "mcp",
              preview: null,
              secret: false,
              type: "enum",
              valid_values: [
                {
                  name: "mcp_oauth_client_id_metadata_policy.disabled",
                  value: "disabled",
                },
                {
                  name: "mcp_oauth_client_id_metadata_policy.approved_domains",
                  value: "approved_domains",
                },
                {
                  name: "mcp_oauth_client_id_metadata_policy.any_domain",
                  value: "any_domain",
                },
              ],
              translate_names: true,
            },
          ],
        }),
      ];
    });

    await visit("/admin/site_settings?filter=mcp%20client%20id%20metadata");

    assert
      .dom(".admin-site-settings-category-nav__item.mcp a")
      .hasAttribute(
        "title",
        i18n("admin.site_settings.categories.mcp"),
        "the MCP category has a translated label"
      );
    assert
      .dom(
        '[data-setting="mcp_oauth_client_id_metadata_policy"] .form-kit__control-select'
      )
      .hasValue("any_domain", "CIMD from any domain is selected by default");
    assert
      .dom(
        '[data-setting="mcp_oauth_client_id_metadata_policy"] option[value="disabled"]'
      )
      .hasText(i18n("mcp_oauth_client_id_metadata_policy.disabled"));
    assert
      .dom(
        '[data-setting="mcp_oauth_client_id_metadata_policy"] option[value="approved_domains"]'
      )
      .hasText(i18n("mcp_oauth_client_id_metadata_policy.approved_domains"));
    assert
      .dom(
        '[data-setting="mcp_oauth_client_id_metadata_policy"] option[value="any_domain"]'
      )
      .hasText(i18n("mcp_oauth_client_id_metadata_policy.any_domain"));
  });

  // parity: all-settings.all-results-if-current-category
  test("shows all_results if current category has none", async function (assert) {
    await visit("/admin/site_settings");

    await click(".admin-nav .basic a");
    assert.strictEqual(currentURL(), "/admin/site_settings/category/basic");

    await fillIn("#setting-filter", "menu");
    assert.strictEqual(
      currentURL(),
      "/admin/site_settings/category/basic?filter=menu"
    );

    await fillIn("#setting-filter", "contact");
    assert.strictEqual(
      currentURL(),
      "/admin/site_settings/category/all_results?filter=contact"
    );
  });

  // parity: all-settings.filters-domain-lists
  test("filters * and ? for domain lists", async (assert) => {
    pretender.put("/admin/site_settings/blocked_onebox_domains", () => [200]);

    await visit("/admin/site_settings");
    await fillIn("#setting-filter", "domains");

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

  // parity: all-settings.nav-menu-items-have-titles
  test("nav menu items have titles", async (assert) => {
    await visit("/admin/site_settings");

    const navItems = [
      ...document.querySelectorAll(".admin-nav .nav-stacked li a"),
    ];
    for (const item of navItems) {
      assert
        .dom(item)
        .hasAttribute(
          "title",
          item.innerText,
          "menu item has title, and the title is equal to menu item's label"
        );
    }
  });

  // parity: all-settings.perform-fuzzy-search
  test("can perform fuzzy search", async function (assert) {
    await visit("/admin/site_settings");

    await fillIn("#setting-filter", "top_menu");
    assert.dom(".row.setting").exists({ count: 1 });

    await fillIn("#setting-filter", "tmenu");
    assert.dom(".row.setting").exists({ count: 1 });

    // ensures fuzzy search limiter is in place
    await fillIn("#setting-filter", "obo");
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/onebox/);

    // ensures fuzzy search limiter doesn't limit too much
    await fillIn("#setting-filter", "blocked_onebox_domains");
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/onebox/);

    // ensures keyword search is working
    await fillIn("#setting-filter", "blah");
    assert.dom(".row.setting").exists({ count: 1 });
    assert.dom(".row.setting").hasText(/username/);
  });
});
