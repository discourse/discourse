import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";
import AiExternalAgentConnect from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-connect";

const AGENTS_URL = "/admin/plugins/discourse-ai/ai-agents.json";
const PICKER = ".ai-external-agent-connect__picker";

module("Integration | Component | AiExternalAgentConnect", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.replaceWith = sinon.stub(
      this.owner.lookup("service:router"),
      "replaceWith"
    );
    pretender.post(AGENTS_URL, (request) => {
      this.sent = JSON.parse(request.requestBody).ai_agent;
      return response({ ai_agent: { id: 3, name: "Concierge" } });
    });
    pretender.get("/admin/users/bots/username_suggestion.json", () =>
      response({ username: "" })
    );
    this.renderConnect = async (bots) => {
      const model = {
        bots,
        groups: [{ id: 10, name: "trust_level_0" }],
        feature: { enabled: true },
        agents: { content: [], resultSetMeta: { llms: [] } },
      };
      await render(
        <template><AiExternalAgentConnect @model={{model}} /></template>
      );
      await formKit().field("name").fillIn("Concierge");
      await formKit().field("description").fillIn("Answers guests");
    };
  });

  // parity: plugin-ai.agents.external.connect-existing
  test("connects a bot no other agent uses", async function (assert) {
    await this.renderConnect([
      { id: -20, username: "free_bot", has_api_key: true },
      { id: -21, username: "busy_bot", agent_name: "Researcher" },
    ]);

    await selectKit(PICKER).expand();
    assert.deepEqual(
      findAll(`${PICKER} .ai-external-agent-connect__candidate-status`).map(
        (status) => status.textContent.trim()
      ),
      [
        i18n("discourse_ai.ai_agent.external.has_api_key"),
        i18n("discourse_ai.ai_agent.external.used_by", { name: "Researcher" }),
      ]
    );
    assert
      .dom(`${PICKER} .select-kit-row[data-value='-21']`)
      .hasClass("disabled");

    await selectKit(PICKER).selectRowByValue(-20);
    await formKit().submit();

    assert.strictEqual(this.sent.user_id, -20);
    assert.true(this.sent.external_bot);
    assert.deepEqual(this.replaceWith.firstCall.args, [
      "adminPlugins.show.discourse-ai-agents.external-edit",
      3,
    ]);
  });

  // parity: plugin-ai.agents.external.connect-new
  test("creates a bot when there is none to connect", async function (assert) {
    await this.renderConnect([]);

    assert.dom(PICKER).doesNotExist("starts on a new bot");
    await formKit().field("bot_username").fillIn("concierge_bot");
    await formKit().submit();

    assert.true(this.sent.create_bot);
    assert.strictEqual(this.sent.bot_username, "concierge_bot");
    assert.strictEqual(this.sent.bot_trust_level, 2);
    assert.true(this.sent.generate_api_key);
  });

  // parity: plugin-ai.agents.external.connect-refused
  test("shows why a bot wasn't connected and keeps the form", async function (assert) {
    pretender.post(AGENTS_URL, () =>
      response(422, { errors: ["Username is taken"] })
    );
    await this.renderConnect([]);

    await formKit().field("bot_username").fillIn("concierge_bot");
    await click(".form-kit__button[type='submit']");

    assert.dom(".form-kit__errors-summary").includesText("Username is taken");
    assert.form().field("name").hasValue("Concierge");
    assert.true(this.replaceWith.notCalled);
  });
});
