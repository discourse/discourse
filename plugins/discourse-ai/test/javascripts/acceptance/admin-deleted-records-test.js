import { currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const AI = "/admin/plugins/discourse-ai";

acceptance("Discourse AI | Deleted records", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true });
  needs.pretender((server, helper) => {
    server.get(`${AI}.json`, () =>
      helper.response({
        id: "discourse-ai",
        name: "discourse-ai",
        enabled: true,
        admin_route: { label: "discourse_ai.title", location: "discourse-ai" },
      })
    );
    server.get("/permalink-check.json", () =>
      helper.response({ found: false, html: "" })
    );

    const none = (path, key) =>
      server.get(`${AI}/${path}`, () =>
        helper.response({ [key]: [], meta: {} })
      );
    none("ai-agents", "ai_agents");
    none("ai-decision-models", "ai_decision_models");
    none("ai-embeddings", "ai_embeddings");
    none("ai-llms", "ai_llms");
    none("ai-mcp-servers", "ai_mcp_servers");
    none("ai-tools", "ai_tools");
  });

  for (const page of [
    "ai-agents/9/edit",
    "ai-decision-models/9/edit",
    "ai-embeddings/9/edit",
    "ai-llms/9/edit",
    "ai-tools/9/edit",
    "ai-tools/mcp-servers/9/edit",
  ]) {
    test(`${page} says the page doesn't exist`, async function (assert) {
      await visit(`${AI}/${page}`);

      assert.strictEqual(currentURL(), "/404");
    });
  }
});
