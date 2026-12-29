import { click, find, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import ModalContainer from "discourse/components/modal-container";
import { restoreBaseUri, setupURL } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import AiExternalAgentInstructions from "discourse/plugins/discourse-ai/discourse/components/ai-external-agent-instructions";

const AGENT = {
  id: 42,
  name: "Support & onboarding",
  setup: { instructions_copied: false },
  user_id: -1201,
  user: { username: "support_bot" },
};

module(
  "Integration | Component | AiExternalAgentInstructions",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(restoreBaseUri);

    test("copies the same instructions from the setup step and its dialog", async function (assert) {
      const writeText = sinon.stub().resolves();
      sinon.stub(window.navigator, "clipboard").get(() => ({ writeText }));
      setupURL(null, "https://example.com/forum", "/forum");
      pretender.get("/forum/session/csrf", () =>
        response({ csrf: "test-token" })
      );
      pretender.put(
        "/forum/admin/plugins/discourse-ai/ai-agents/42/instructions-copied.json",
        () => {
          assert.step("saved");
          return [204, {}, ""];
        }
      );
      await render(
        <template>
          <ModalContainer />
          <ul><AiExternalAgentInstructions @agent={{AGENT}} /></ul>
        </template>
      );

      const dialog = ".ai-external-agent-instructions-modal";
      const viewButton = ".ai-external-agent-instructions__view";
      const stepTitle =
        ".ai-external-agent-instructions .ai-external-agent-setup__title";
      await click(viewButton);
      await click(`${dialog} .modal-close`);
      writeText.rejects(new Error("Clipboard unavailable"));
      await click(".ai-external-agent-instructions__copy");
      assert
        .dom(stepTitle)
        .hasText(
          "Instructions for your bot",
          "a failed copy keeps the step pending"
        );
      assert.verifySteps([], "viewing and failed copies do not mark the step");
      writeText.resolves();
      await click(".ai-external-agent-instructions__copy");
      assert
        .dom(stepTitle)
        .hasText("Instructions copied", "a successful copy completes the step");
      assert
        .dom(dialog)
        .doesNotExist("copying from setup leaves the dialog closed");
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

      await click(viewButton);
      const preview = `${dialog} pre`;
      assert.strictEqual(
        find(preview).textContent,
        copied,
        "the preview shows exactly what was copied"
      );
      assert
        .dom(`${preview} a`)
        .doesNotExist("protocol endpoints render as plain text");
      writeText.resetHistory();
      await click(`${dialog} .btn-primary`);
      assert.true(
        writeText.calledOnceWithExactly(copied),
        "the dialog copies its displayed text"
      );
      await click(`${dialog} .modal-close`);
      assert.dom(dialog).doesNotExist("closing returns to setup");
      assert.dom(viewButton).isFocused("focus returns to View instructions");
      assert.verifySteps(["saved"], "completion is saved once for this agent");
    });
  }
);
