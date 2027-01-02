import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const response = (object) => {
  return [200, { "Content-Type": "text/html; charset=utf-8" }, object];
};

const jsonResponse = (object) => {
  return [200, { "Content-Type": "application/json; charset=utf-8" }, object];
};

acceptance("Chat Integration", function (needs) {
  needs.user();

  const discord = {
    name: "discord",
    id: "discord",
    channel_parameters: [],
    site_settings: ["chat_integration_discord_enabled"],
  };
  let savedRule, setupResult;

  needs.hooks.beforeEach(() => {
    savedRule = null;
    setupResult = {};
  });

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
            ...(setupResult.done ? [discord] : []),
          ],
          disabled_providers: setupResult.done ? [] : [discord],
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
                group_name: "night_riders",
                type: "normal",
                tags: [],
                filter: "watch",
                error_key: null,
              },
              {
                id: 99,
                channel_id: 97,
                type: "group_mention",
                group_name: "designers",
                tags: [],
                filter: "watch",
              },
              {
                id: 100,
                channel_id: 97,
                type: "group_message",
                group_name: "support",
                tags: ["urgent"],
                filter: "follow",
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

    server.post(
      "/admin/plugins/discourse-chat-integration/rules",
      ({ requestBody }) => {
        savedRule = new URLSearchParams(requestBody);
        return response({});
      }
    );

    server.post(
      "/admin/plugins/discourse-chat-integration/setup-provider",
      () => {
        if (setupResult.refuse) {
          return [422, {}, JSON.stringify({ errors: ["Not today"] })];
        }
        setupResult.done = true;
        return jsonResponse({});
      }
    );

    server.put(
      "/admin/plugins/discourse-chat-integration/rules/:id",
      (request) => {
        savedRule = new URLSearchParams(request.requestBody);
        return response({});
      }
    );

    server.delete("/admin/plugins/discourse-chat-integration/rules/:id", () => {
      return response({});
    });

    server.post("/admin/plugins/discourse-chat-integration/test", () => {
      return response({});
    });

    server.get("/groups/search.json", () => {
      return jsonResponse([{ id: 41, name: "night_riders" }]);
    });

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

  test("a provider's page ends its breadcrumbs with the provider", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/slack");

    assert
      .dom(".d-breadcrumbs__item:last-child")
      .hasText(i18n("chat_integration.provider.slack.title"));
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

  test("Create channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");
    await click("#create-channel");

    assert.dom(".inline-channel-form").exists("it displays the inline form");

    await fillIn(".inline-channel-form input", "#general");

    await click(".inline-channel-form .btn-primary");

    assert.dom(".inline-channel-form").doesNotExist("form closes on save");
  });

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

  test("Edit rule works with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");
    await click(".edit");

    const modal = "#chat-integration-edit-rule-modal";
    assert.dom(`${modal} .select-kit`).doesNotExist();
    assert.dSelect(".rule-type").hasLabel(i18n("chat_integration.type.normal"));
    assert
      .dom(".rule-type")
      .hasAria("label", i18n("chat_integration.edit_rule_modal.type"));
    assert
      .dom(".rule-filter-chooser .d-icon-circle-exclamation")
      .exists("shows the held filter's icon");
    assert
      .dom(".rule-filter-chooser")
      .hasAria("label", i18n("chat_integration.edit_rule_modal.filter"));
    assert.dom(".rule-group").doesNotExist("a normal rule has no group");

    await dSelect(".rule-filter-chooser").select("mute");
    await dSelect(".rule-type").select("group_mention");
    assert
      .dom(dSelect(".rule-group").combobox())
      .hasAria("label", i18n("chat_integration.edit_rule_modal.group"));

    await dSelect(".rule-group").select(41);
    await click("#save-rule");

    assert.strictEqual(savedRule.get("rule[type]"), "group_mention");
    assert.strictEqual(savedRule.get("rule[filter]"), "mute");
    assert.strictEqual(savedRule.get("rule[group_id]"), "41");
    assert.dom(modal).doesNotExist("modal closes on save");
  });

  test("Delete channel works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    // Open the channel actions dropdown menu and click delete
    await click(".channel-header .fk-d-menu__trigger");
    await click(".delete-channel");

    assert.dom("div.dialog-content").exists("dialog is displayed");
    await click("div.dialog-content .btn-danger");

    assert.dom("div.dialog-content").doesNotExist("dialog has closed");
  });

  test("Delete rule works", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom(".delete").exists();
    await click(".delete");
  });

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

  // parity: plugin-chat-integration.rules.group-rules
  test("says which group's mentions or messages a rule is for", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    assert.dom("tr:nth-child(1) .rule-category").includesText("All categories");
    assert.dom("tr:nth-child(2) .rule-category").includesText("@designers");
    assert.dom("tr:nth-child(3) .rule-category").includesText("support");
    assert.dom("tr:nth-child(3)").includesText("urgent");
  });

  // parity: plugin-chat-integration.rules.new.group-mention
  test("a mention rule asks for a group instead of a category", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");
    await click(".channel-footer button");
    const modal = "#chat-integration-edit-rule-modal";
    assert.dom(`${modal} .category-chooser`).exists();

    const [type, filter] = [0, 1].map((n) =>
      selectKit(`${modal} .form-kit__field:nth-child(${n + 3}) .combo-box`)
    );
    await type.expand();
    await type.selectRowByValue("group_mention");
    await filter.expand();
    await filter.selectRowByValue("follow");
    assert.dom(`${modal} .category-chooser`).doesNotExist();

    const group = selectKit(
      `${modal} .form-kit__field:nth-child(5) .combo-box`
    );
    await group.expand();
    await group.selectRowByValue(41);
    await click("#save-rule");

    assert.strictEqual(savedRule.get("rule[type]"), "group_mention");
    assert.strictEqual(savedRule.get("rule[filter]"), "follow");
    assert.strictEqual(savedRule.get("rule[group_id]"), "41");
    assert.false(Boolean(savedRule.get("rule[category_id]")));
  });

  // parity: plugin-chat-integration.channels.cancel
  test("cancelling a new or edited channel closes its form", async function (assert) {
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    await click("#create-channel");
    await click(".inline-channel-form .btn-default");
    assert.dom(".inline-channel-form").doesNotExist();

    await click(".channel-header .fk-d-menu__trigger");
    await click(".edit-channel");
    await fillIn(".inline-channel-form input", "#random");
    await click(".inline-channel-form .btn-default");
    assert.dom(".inline-channel-form").doesNotExist();
  });

  // parity: plugin-chat-integration.add-provider.refused
  test("says why a provider can't be added", async function (assert) {
    setupResult.refuse = true;
    await visit("/admin/plugins/discourse-chat-integration/providers/dummy");

    await click(".chat-integration-add-provider-trigger");
    await click(".chat-integration-add-provider-button.--discord");

    assert.dom(".dialog-body").includesText("Not today");
    assert.strictEqual(
      currentURL(),
      "/admin/plugins/discourse-chat-integration/providers/dummy"
    );
  });
});
