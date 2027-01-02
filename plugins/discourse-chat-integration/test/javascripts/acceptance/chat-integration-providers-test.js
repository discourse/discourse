import { click, currentURL, find, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PROVIDERS = "/admin/plugins/discourse-chat-integration/providers";

acceptance("Chat Integration | providers", function (needs) {
  let enabled, setups;

  const provider = (name) => ({
    name,
    id: name,
    channel_parameters: [],
    enabled_setting: `chat_integration_${name}_enabled`,
    site_settings: [`chat_integration_${name}_enabled`],
  });

  needs.user();
  needs.hooks.beforeEach(() => {
    enabled = new Set(["teams"]);
    setups = 0;
  });

  needs.pretender((server, helper) => {
    server.get("/admin/plugins/discourse-chat-integration.json", () =>
      helper.response({
        id: "discourse-chat-integration",
        name: "discourse-chat-integration",
        enabled: true,
      })
    );
    server.get(`${PROVIDERS}.json`, () => {
      const all = ["discord", "teams"].map(provider);
      return helper.response({
        enabled_providers: all.filter((p) => enabled.has(p.name)),
        disabled_providers: all.filter((p) => !enabled.has(p.name)),
      });
    });
    server.post(
      "/admin/plugins/discourse-chat-integration/setup-provider",
      ({ requestBody }) => {
        setups++;
        enabled.add(new URLSearchParams(requestBody).get("provider[name]"));
        return helper.response({ success: "OK" });
      }
    );
    server.get("/admin/plugins/discourse-chat-integration/channels", () =>
      helper.response({ channels: [] })
    );
    server.get("/groups/search.json", () => helper.response([]));
    server.get("/admin/config/site_settings.json", ({ queryParams }) => {
      const names = [
        queryParams["filter_names[]"] ?? queryParams.filter_names,
      ].flat();
      return helper.response({
        site_settings: names.map((name) => ({
          setting: name,
          type: "bool",
          value: String(enabled.has(name.split("_")[2])),
        })),
      });
    });
    server.put("/admin/site_settings/bulk_update.json", ({ requestBody }) => {
      for (const name of ["discord", "teams"]) {
        const value = new URLSearchParams(requestBody).get(
          `settings[chat_integration_${name}_enabled][value]`
        );
        if (value === "false") {
          enabled.delete(name);
        }
      }
      return helper.response({ success: "OK" });
    });
  });

  test("a provider needing no settings is added without asking", async function (assert) {
    await visit(PROVIDERS);
    await click(".chat-integration-add-provider-trigger");
    await click(".chat-integration-add-provider-button.--discord");

    assert.dom(".dialog-content").doesNotExist();
    assert.strictEqual(currentURL(), `${PROVIDERS}/discord`);
  });

  test("a double-click sets a provider up once", async function (assert) {
    enabled.clear();
    await visit(PROVIDERS);

    const button = find(".chat-integration-popular-provider-setup.--discord");
    button.click();
    button.click();
    await settled();

    assert.strictEqual(setups, 1);
    assert.strictEqual(currentURL(), `${PROVIDERS}/discord`);
    assert.dom(".dialog-body").doesNotExist("nothing went wrong");
  });

  test("switching off the provider on its page goes to the next one", async function (assert) {
    enabled.add("discord");
    await visit(`${PROVIDERS}/discord`);
    await click("[data-name='chat_integration_discord_enabled'] input");
    await click(".d-floating-control-bar .btn-primary");

    assert.strictEqual(currentURL(), `${PROVIDERS}/teams`);
  });

  test("switching off the last provider shows the providers list", async function (assert) {
    await visit(`${PROVIDERS}/teams`);
    await click("[data-name='chat_integration_teams_enabled'] input");
    await click(".d-floating-control-bar .btn-primary");

    assert.strictEqual(currentURL(), PROVIDERS);
    assert.dom(".chat-integration-popular-provider-setup.--teams").exists();
  });

  test("a disabled provider's page goes to the providers", async function (assert) {
    await visit(`${PROVIDERS}/discord`);

    assert.strictEqual(currentURL(), `${PROVIDERS}/teams`);
  });
});
