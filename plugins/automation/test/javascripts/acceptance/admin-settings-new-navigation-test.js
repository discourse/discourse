import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function stubAutomation(server, helper) {
  server.get("/admin/plugins/automation.json", () =>
    helper.response({
      id: "automation",
      name: "automation",
      enabled: true,
      has_settings: true,
      humanized_name: "Automation",
      is_discourse_owned: true,
      admin_route: {
        label: "discourse_automation.title",
        location: "automation",
        use_new_show_route: true,
      },
    })
  );
  server.get("/admin/plugins/automation/automations.json", () =>
    helper.response({ automations: [] })
  );
  server.get("/admin/config/site_settings.json", () =>
    helper.response({
      site_settings: [
        {
          setting: "discourse_automation_enabled",
          value: "true",
          default: "false",
          type: "bool",
          plugin: "automation",
          description: "Enable the discourse-automation plugin",
        },
      ],
    })
  );
  server.get("/admin/features/registry.json", () =>
    helper.response({
      adminFeatures: {
        redirects: [
          {
            from: "/admin/plugins/automation/settings",
            to: "/admin/features/community/automation/automations",
          },
        ],
      },
      adminTabSettings: {},
    })
  );
}

// As config/admin_features.yml places it.
function addAutomationFeature() {
  addAdminFeature({
    section: "community",
    item: {
      id: "automation",
      name: "Automation",
      icon: "bolt",
      plugin: "automation",
    },
    tabs: [
      {
        id: "automations",
        name: "Automations",
        route: "adminPlugins.show.automation",
        routeModels: ["automation"],
        settingsPage: true,
        plugin: "automation",
      },
    ],
  });
}

acceptance("Automation settings page, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({
    discourse_automation_enabled: true,
    admin_new_navigation: true,
  });
  needs.pretender(stubAutomation);

  test("the plugin's settings page opens the automations list", async function (assert) {
    addAutomationFeature();

    await visit("/admin/plugins/automation/settings");

    assert.strictEqual(currentURL(), "/admin/plugins/automation/automation");
  });
});

acceptance("Automation settings page, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_automation_enabled: true });
  needs.pretender(stubAutomation);

  test("the plugin's settings page stays", async function (assert) {
    await visit("/admin/plugins/automation/settings");

    assert.strictEqual(currentURL(), "/admin/plugins/automation/settings");
    assert
      .dom("[data-setting='discourse_automation_enabled']")
      .exists("today's list of the plugin's settings");
  });
});
