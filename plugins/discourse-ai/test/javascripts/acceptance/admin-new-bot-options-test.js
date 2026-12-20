import { getOwner } from "@ember/owner";
import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

const NEW_BOT_BUTTON = ".admin-users__subheader-new-bot";

acceptance("Discourse AI - Admin new bot options", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_ai_enabled: true });
  needs.pretender((server, helper) => {
    server.get("/admin/users/list/bots.json", () => helper.response([]));
  });

  // parity: plugin-ai.pbc.new-bot-options
  test("the New bot chooser offers AI agent and external AI bot flows", async function (assert) {
    await visit("/admin/users/list/bots");

    const router = getOwner(this).lookup("service:router");
    const transition = sinon.stub(router, "transitionTo");
    const dropdown = selectKit(NEW_BOT_BUTTON);
    const urlFor = async (value) => {
      await dropdown.expand();
      await dropdown.selectRowByValue(value);
      return router.urlFor(...transition.lastCall.args);
    };

    await dropdown.expand();
    assert.deepEqual(
      dropdown.displayedContent().map(({ id }) => id),
      ["bot", "ai-agent", "external-ai-bot"],
      "lists the AI flows after the generic bot"
    );
    assert.strictEqual(
      dropdown.rowByValue("ai-agent").label(),
      i18n("discourse_ai.ai_agent.new_bot_option.label")
    );
    assert.strictEqual(
      dropdown.rowByValue("external-ai-bot").label(),
      i18n("discourse_ai.ai_agent.external_bot_option.label")
    );
    await dropdown.collapse();

    assert.strictEqual(
      await urlFor("ai-agent"),
      "/admin/plugins/discourse-ai/ai-agents/new?source=bots",
      "AI agent opens the new agent form sourced from bots"
    );
    assert.strictEqual(
      await urlFor("external-ai-bot"),
      "/admin/plugins/discourse-ai/ai-agents/external/new",
      "external AI bot opens the external agent form"
    );
  });
});
