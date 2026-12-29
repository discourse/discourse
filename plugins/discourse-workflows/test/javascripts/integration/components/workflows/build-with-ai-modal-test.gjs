import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import BuildWithAiModal from "discourse/plugins/discourse-workflows/admin/components/workflows/build-with-ai-modal";

module(
  "Integration | Component | Workflows | BuildWithAiModal",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: plugin-workflows.new.ai-prompt
    test("saves a new workflow when the first prompt is sent", async function (assert) {
      const saveNewWorkflow = async () => {
        assert.step("saved");
        return 7;
      };
      pretender.post(
        "/admin/plugins/discourse-workflows/workflows/7/ai/author.json",
        () => {
          assert.step("prompted");
          return response({ session_id: 1, generation_id: "abc" });
        }
      );

      await render(
        <template>
          <BuildWithAiModal
            @onSaveNewWorkflow={{saveNewWorkflow}}
            @open={{true}}
          />
        </template>
      );
      assert.verifySteps([]);

      await fillIn(".workflows-canvas__ai-prompt", "Close old topics");
      await click(".workflows-canvas__ai-panel-actions .btn-primary");

      assert.verifySteps(["saved", "prompted"]);
    });
  }
);
