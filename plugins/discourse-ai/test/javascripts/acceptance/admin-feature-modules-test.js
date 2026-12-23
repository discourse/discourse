import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const MODULES = "/admin/plugins/discourse-ai/ai-features";

function stubModules(server, helper) {
  server.get("/admin/plugins/discourse-ai.json", () =>
    helper.response({
      id: "discourse-ai",
      name: "discourse-ai",
      enabled: true,
      has_settings: true,
      humanized_name: "AI",
      admin_route: {
        label: "discourse_ai.title",
        location: "discourse-ai",
        use_new_show_route: true,
      },
    })
  );
  server.get(MODULES, () =>
    helper.response({
      ai_features: [
        {
          id: 1,
          module_name: "summarization",
          module_enabled: true,
          features: [],
        },
        {
          id: 6,
          module_name: "ai_helper",
          module_enabled: true,
          features: [],
        },
        {
          id: 11,
          module_name: "automation_triage",
          module_enabled: true,
          features: [{ name: "Triage spam", agents: [], llm_models: [] }],
        },
      ],
    })
  );
  server.get("/admin/config/site_settings.json", ({ queryParams }) => {
    const names =
      queryParams.filter_names ??
      (queryParams.filter_area === "ai-features/ai_helper"
        ? ["ai_helper_enabled", "ai_helper_allowed_in_pm"]
        : ["ai_summarization_enabled"]);
    return helper.response({
      site_settings: names.map((setting) => ({
        setting,
        humanized_name: setting,
        type: "bool",
        value: "false",
      })),
    });
  });
  server.get("/admin/features/registry.json", () =>
    helper.response({ adminFeatures: { redirects: [] }, adminTabSettings: {} })
  );
}

// As config/admin_features.yml places them.
function addModuleFeatures() {
  for (const [id, moduleName, toggleSetting] of [
    ["ai-helper", "ai_helper", "ai_helper_enabled"],
    ["summaries", "summarization", "ai_summarization_enabled"],
    ["posts-triage", "automation_triage"],
    ["automated-reports", "automation_reports"],
  ]) {
    addAdminFeature({
      section: "ai",
      item: {
        id,
        name: id,
        icon: "robot",
        plugin: "discourse-ai",
        toggleSetting,
      },
      tabs: [
        {
          id: "settings",
          name: "Settings",
          route: "adminPlugins.show.discourse-ai-features.edit",
          routeModels: ["discourse-ai", moduleName],
          settingsPage: true,
          plugin: "discourse-ai",
        },
      ],
    });
  }
}

acceptance("AI modules, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true, admin_new_navigation: true });
  needs.pretender(stubModules);
  needs.hooks.beforeEach(addModuleFeatures);

  test("a module's settings are a simple form under the feature's header", async function (assert) {
    await visit(`${MODULES}/ai_helper/edit`);

    assert.dom(".admin-feature-item[data-feature-id='ai-helper']").exists();
    assert
      .dom(".admin-ai-features-edit h2.admin-config-area__title")
      .doesNotExist();
    assert.dom(".back-button").doesNotExist();
    assert
      .dom(".admin-settings-form [data-name='ai_helper_allowed_in_pm']")
      .exists();
    assert
      .dom(".admin-settings-form [data-name='ai_helper_enabled']")
      .doesNotExist("the header has its switch");
  });

  test("going from one module to another shows the second one's settings", async function (assert) {
    await visit(`${MODULES}/ai_helper/edit`);
    await visit(`${MODULES}/summarization/edit`);

    assert.dom("[data-module-name='summarization']").exists({ count: 1 });
    assert.dom("[data-name='ai_helper_allowed_in_pm']").doesNotExist();
  });

  test("an automation module lists its automations", async function (assert) {
    await visit(`${MODULES}/automation_triage/edit`);

    assert.dom(".ai-features-list").includesText("Triage spam");
  });

  test("an automation module without Automation says what it needs", async function (assert) {
    await visit(`${MODULES}/automation_reports/edit`);

    assert
      .dom(".admin-ai-features-edit__unavailable")
      .hasText(i18n("discourse_ai.features.automation_unavailable"));
  });

  test("a module opened from the list by its id leads back to the list", async function (assert) {
    await visit(MODULES);
    await visit(`${MODULES}/6/edit`);

    assert.strictEqual(currentURL(), `${MODULES}/ai_helper/edit`);

    await click(".back-button");

    assert.strictEqual(currentURL(), MODULES);
  });
});

acceptance("AI modules, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true });
  needs.pretender(stubModules);
  needs.hooks.beforeEach(addModuleFeatures);

  test("a module keeps today's page and address", async function (assert) {
    await visit(`${MODULES}/6/edit`);

    assert.strictEqual(currentURL(), `${MODULES}/6/edit`);
    assert.dom(".admin-config-area__title").exists();
    assert.dom(".back-button").exists();
    assert.dom(".ai-feature-editor [data-name='ai_helper_enabled']").exists();
  });

  test("a module that isn't there leads to the list", async function (assert) {
    await visit(`${MODULES}/automation_reports/edit`);

    assert.strictEqual(currentURL(), MODULES);
  });
});
