import { click, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { restoreBaseUri, setupURL } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import AiExternalAgentInstructions from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-instructions";

const AGENT = {
  name: "Support & onboarding",
  user_id: -1201,
  user: { username: "support_bot" },
};

module(
  "Integration | Component | AiExternalAgentInstructions",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(restoreBaseUri);

    test("copies the full instructions without opening the card", async function (assert) {
      const writeText = sinon.stub().resolves();
      sinon.stub(window.navigator, "clipboard").get(() => ({ writeText }));
      setupURL(null, "https://example.com/forum", "/forum");
      await render(
        <template><AiExternalAgentInstructions @agent={{AGENT}} /></template>
      );

      const preview = ".ai-external-agent-instructions pre";
      assert.dom(preview).doesNotExist("instructions start collapsed");
      await click(".ai-external-agent-instructions__copy");
      assert.dom(preview).doesNotExist("copying leaves the card collapsed");
      const copied = writeText.lastCall.args[0];
      assert.true(
        copied.startsWith(
          'You are "Support & onboarding", a bot on the Discourse site https://example.com/forum.\n'
        ),
        "keeps the name and the full site URL"
      );
      assert.true(
        copied.includes(
          "  Api-Key: <your bot API key>\n  Api-Username: support_bot\n"
        ),
        "shows the header format without supplying a credential"
      );
      assert.true(
        copied.includes('   Reply only when it returns {"allowed": true}.\n'),
        "preserves the literal JSON response"
      );

      await click(".admin-config-area-card__toggle-button");
      assert.strictEqual(
        find(preview).textContent,
        copied,
        "the preview shows exactly what was copied"
      );
      assert
        .dom(`${preview} a`)
        .doesNotExist("protocol endpoints render as plain text");
    });
  }
);
