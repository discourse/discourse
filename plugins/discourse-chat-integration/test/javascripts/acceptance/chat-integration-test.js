import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const response = (object) => {
  return [200, { "Content-Type": "text/html; charset=utf-8" }, object];
};

const jsonResponse = (object) => {
  return [200, { "Content-Type": "application/json; charset=utf-8" }, object];
};

acceptance("Chat Integration", function (needs) {
  needs.user();

  needs.pretender((server) => {
    server.get("/admin/plugins/discourse-chat-integration.json", () => {
      return jsonResponse({
        id: "discourse-chat-integration",
        name: "discourse-chat-integration",
        about: "Test plugin",
        version: "1.0.0",
        enabled: true,
      });
    });

    server.get(
      "/admin/plugins/discourse-chat-integration/providers.json",
      () => {
        return jsonResponse({
          enabled_providers: [
            {
              name: "dummy",
              id: "dummy",
              channel_parameters: [{ key: "somekey", regex: "^\\S+$" }],
            },
          ],
        });
      }
    );

    server.get("/admin/plugins/discourse-chat-integration/channels", () => {
      return jsonResponse({
        channels: [
          {
            id: 97,
            provider: "dummy",
            data: { somekey: "#general" },
            rules: [
              {
                id: 98,
                channel_id: 97,
                category_id: null,
                team_id: null,
                type: "normal",
                tags: [],
                filter: "watch",
                error_key: null,
              },
            ],
          },
        ],
      });
    });

    server.post("/admin/plugins/discourse-chat-integration/channels", () => {
      return response({});
    });

    server.put("/admin/plugins/discourse-chat-integration/channels/:id", () => {
      return response({});
    });

    server.delete(
      "/admin/plugins/discourse-chat-integration/channels/:id",
      () => {
        return response({});
      }
    );

    server.post("/admin/plugins/discourse-chat-integration/rules", () => {
      return response({});
    });

    server.put("/admin/plugins/discourse-chat-integration/rules/:id", () => {
      return response({});
    });

    server.delete("/admin/plugins/discourse-chat-integration/rules/:id", () => {
      return response({});
    });

    server.post("/admin/plugins/discourse-chat-integration/test", () => {
      return response({});
    });

    server.get("/groups/search.json", () => {
      return jsonResponse([]);
    });

    server.get("/admin/config/site_settings.json", () => {
      return jsonResponse({ site_settings: [] });
    });
  });

  // parity: plugin-chat-integration.rules-load-successfully
  test("Rules load successfully", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert
      .dom("#admin-plugin-chat-integration .d-table")
      .exists("it shows the table of rules");

    assert
      .dom(
        "#admin-plugin-chat-integration .d-table .d-table__cell.--overview.rule-filter"
      )
      .hasText(/All posts and replies/, "rule displayed");
  });

  // parity: plugin-chat-integration.create-channel-works
  test("Create channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");
    await click("#create-channel");

    assert.dom(".inline-channel-form").exists("it displays the inline form");

    await fillIn(".inline-channel-form input", "#general");

    await click(".inline-channel-form .btn-primary");

    assert.dom(".inline-channel-form").doesNotExist("form closes on save");
  });

  // parity: plugin-chat-integration.edit-channel-works
  test("Edit channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    // Open the channel actions dropdown menu
    await click(".channel-header .fk-d-menu__trigger");
    await click(".edit-channel");

    assert.dom(".inline-channel-form").exists("it displays the inline form");

    await fillIn(".inline-channel-form input", "#random");

    await click(".inline-channel-form .btn-primary");

    assert
      .dom(".channel-title .inline-channel-form")
      .doesNotExist("form closes on save");
  });

  // parity: plugin-chat-integration.create-rule-works
  test("Create rule works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom(".channel-footer button").exists("create button is displayed");

    await click(".channel-footer button");

    assert
      .dom("#chat-integration-edit-rule-modal")
      .exists("modal opens on edit");
    assert.dom("#save-rule").isEnabled();

    await click("#save-rule");

    assert
      .dom("#chat-integration-edit-rule-modal")
      .doesNotExist("modal closes on save");
  });

  // parity: plugin-chat-integration.edit-rule-works
  test("Edit rule works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom(".edit").exists("edit button is displayed");

    await click(".edit");

    assert
      .dom("#chat-integration-edit-rule-modal")
      .exists("modal opens on edit");
    assert.dom("#save-rule").isEnabled();

    await click("#save-rule");

    assert
      .dom("#chat-integration-edit-rule-modal")
      .doesNotExist("modal closes on save");
  });

  // parity: plugin-chat-integration.delete-channel-works
  test("Delete channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    // Open the channel actions dropdown menu and click delete
    await click(".channel-header .fk-d-menu__trigger");
    await click(".delete-channel");

    assert.dom("div.dialog-content").exists("dialog is displayed");
    await click("div.dialog-content .btn-danger");

    assert.dom("div.dialog-content").doesNotExist("dialog has closed");
  });

  // parity: plugin-chat-integration.delete-rule-works
  test("Delete rule works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom(".delete").exists();
    await click(".delete");
  });

  // parity: plugin-chat-integration.provider.view-settings
  test("View provider settings opens the plugin settings filtered to the provider", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");
    await click("#view-provider-settings");

    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-chat-integration/settings?filter=chat_integration_dummy"
    );
  });

  // parity: plugin-chat-integration.test-channel-works
  test("Test channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    // Open the channel actions dropdown menu and click test
    await click(".channel-header .fk-d-menu__trigger");
    await click(".test-channel");

    assert.dom("#chat-integration-test-modal").exists("it displays the modal");
    assert.dom("#send-test").isDisabled();

    await fillIn("#choose-topic-title", "9318");
    await click("#chat-integration-test-modal .radio");

    assert.dom("#send-test").isEnabled();

    await click("#send-test");

    assert
      .dom("#chat-integration-test-modal")
      .exists("modal doesn't close on send");
    assert
      .dom("#chat-integration-test-modal .alert-success")
      .exists("success message displayed");
  });
});

acceptance("Chat Integration - new admin navigation", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });

  needs.pretender((server) => {
    server.get("/admin/plugins/discourse-chat-integration.json", () =>
      jsonResponse({
        id: "discourse-chat-integration",
        name: "discourse-chat-integration",
        enabled: true,
      })
    );

    server.get("/admin/plugins/discourse-chat-integration/providers.json", () =>
      jsonResponse({
        enabled_providers: [
          {
            name: "dummy",
            id: "dummy",
            channel_parameters: [],
            site_settings: ["dummy_provider_enabled"],
          },
          {
            name: "slack",
            id: "slack",
            channel_parameters: [],
            site_settings: [
              "chat_integration_slack_enabled",
              "chat_integration_slack_access_token",
              "chat_integration_slack_outbound_webhook_url",
              "chat_integration_slack_username",
            ],
          },
        ],
      })
    );

    server.get("/admin/plugins/discourse-chat-integration/channels", () =>
      jsonResponse({ channels: [] })
    );

    server.get("/admin/features/registry.json", () =>
      jsonResponse({ adminFeatures: { redirects: [] }, adminTabSettings: {} })
    );

    server.get("/admin/config/site_settings.json", ({ queryParams }) => {
      const names = [
        queryParams["filter_names[]"] ?? queryParams.filter_names,
      ].flat();
      return jsonResponse({
        site_settings: names.map((setting) => ({
          setting,
          humanized_name: setting,
          type: setting.endsWith("_enabled") ? "bool" : "string",
          value: "",
        })),
      });
    });
  });

  test("a provider's settings are on its page", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom("#view-provider-settings").doesNotExist();
    assert
      .dom(".chat-integration-provider-settings [data-group='setup']")
      .doesNotExist();
    assert
      .dom(".chat-integration-provider-settings [data-group='settings']")
      .includesText("Settings");
    assert
      .dom("[data-name='dummy_provider_enabled']")
      .exists("the provider's switch is a setting on its page");
  });

  test("Slack's setup form leads its settings", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/slack");

    const setup = ".chat-integration-provider-settings [data-group='setup']";
    const rest = ".chat-integration-provider-settings [data-group='settings']";
    assert.dom(setup).includesText("Connection");
    assert
      .dom(`${setup} [data-name='chat_integration_slack_access_token']`)
      .exists();
    assert
      .dom(`${rest} [data-name='chat_integration_slack_access_token']`)
      .doesNotExist();
    assert
      .dom(`${rest} [data-name='chat_integration_slack_username']`)
      .exists();
  });
});
