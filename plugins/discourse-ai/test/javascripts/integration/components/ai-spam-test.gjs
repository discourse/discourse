import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import AiSpam from "discourse/plugins/discourse-ai/discourse/components/ai-spam";

const LLM = ".ai-spam__llm-selector";
const DECISION_MODEL = ".ai-spam__decision-model-selector";
const AGENT = ".ai-spam__agent-selector";

module("Integration | Component | AiSpam", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.enable_new_select_controls = true;
  });

  test("saves the picked models and agent", async function (assert) {
    let saved;
    pretender.put("/admin/plugins/discourse-ai/ai-spam.json", (request) => {
      saved = Object.fromEntries(new URLSearchParams(request.requestBody));
      return response({});
    });
    const model = {
      available_agents: [
        { id: -31, name: "Spam detector" },
        { id: 4, name: "Strict detector" },
      ],
      available_decision_models: [{ id: 7, name: "Small classifier" }],
      available_llms: [
        { id: 1, name: "First model" },
        { id: 2, name: "Second model" },
      ],
      ai_agent_id: -31,
      llm_id: 1,
      stats: { daily_data: [] },
    };

    await render(<template><AiSpam @model={{model}} /></template>);

    assert.dom("#ai-spam-llm-label").hasText("Select LLM");
    assert
      .dom(`${LLM} [role='combobox']`)
      .hasAria("labelledby", "ai-spam-llm-label");
    assert
      .dom(`${DECISION_MODEL} [role='combobox']`)
      .hasAria("label", "Select decision model");
    assert.dom("#ai-spam-agent-label").hasText("Select agent");
    assert
      .dom(`${AGENT} [role='combobox']`)
      .hasAria("labelledby", "ai-spam-agent-label");
    assert.dSelect(LLM).hasLabel("First model");
    assert.dSelect(DECISION_MODEL).hasNoSelection();

    await dSelect(LLM).select(2);
    await dSelect(DECISION_MODEL).select(7);
    await dSelect(AGENT).select(4);
    await click(".ai-spam__instructions-save");

    assert.strictEqual(saved.llm_model_id, "2");
    assert.strictEqual(saved.decision_model_id, "7");
    assert.strictEqual(saved.ai_agent_id, "4");

    await dSelect(LLM).open();
    await click("[role='option'].--none");

    assert.dom(AGENT).doesNotExist("the agent needs a language model");

    await click(".ai-spam__instructions-save");

    assert.strictEqual(saved.llm_model_id, "");
  });
});
