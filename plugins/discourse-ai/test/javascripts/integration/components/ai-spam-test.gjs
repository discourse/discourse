import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiSpam from "discourse/plugins/discourse-ai/discourse/components/ai-spam";

const SPAM_URL = "/admin/plugins/discourse-ai/ai-spam.json";
const TOGGLE = ".ai-spam__toggle";

const model = (overrides = {}) => ({
  is_enabled: true,
  llm_id: 1,
  ai_agent_id: 10,
  custom_instructions: "Saved instructions",
  available_llms: [{ id: 1, name: "Fast chat" }],
  available_agents: [
    { id: 10, name: "Spam detector" },
    { id: 11, name: "Strict detector" },
  ],
  stats: {},
  ...overrides,
});

module("Integration | Component | AiSpam", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-ai.spam.agent
  test("saves the chosen agent", async function (assert) {
    let sent;
    pretender.put(SPAM_URL, (request) => {
      sent = parsePostData(request.requestBody);
      return response({});
    });
    const spam = model();
    await render(<template><AiSpam @model={{spam}} /></template>);

    const agents = selectKit(".ai-spam__agent-selector");
    assert.strictEqual(agents.header().name(), "Spam detector");

    await agents.expand();
    await agents.selectRowByValue(11);
    await click(".ai-spam__instructions-save");

    assert.strictEqual(sent.ai_agent_id, "11");
  });

  // parity: plugin-ai.spam.save.refused
  test("shows why the settings weren't saved and keeps the draft", async function (assert) {
    pretender.put(SPAM_URL, () =>
      response(422, { errors: ["Pick another model"] })
    );
    const spam = model();
    await render(
      <template><DialogHolder /><AiSpam @model={{spam}} /></template>
    );

    await fillIn(".ai-spam__instructions-input", "Draft instructions");
    await click(".ai-spam__instructions-save");

    assert.dom(".dialog-body").includesText("Pick another model");
    assert.dom(".ai-spam__instructions-input").hasValue("Draft instructions");
  });

  // parity: plugin-ai.spam.test.draft
  test("tests a post with instructions that aren't saved yet", async function (assert) {
    let sent;
    pretender.post(
      "/admin/plugins/discourse-ai/ai-spam/test.json",
      (request) => {
        sent = parsePostData(request.requestBody);
        return response({ is_spam: true, reason: "Sells watches" });
      }
    );
    const spam = model();
    await render(
      <template><ModalContainer /><AiSpam @model={{spam}} /></template>
    );

    await fillIn(".ai-spam__instructions-input", "Draft instructions");
    await click(".ai-spam__instructions-save + .btn");
    await fillIn(".spam-test-modal input", "/t/1/2");
    await click(".spam-test-modal__run-button");

    assert.strictEqual(sent.post_url, "/t/1/2");
    assert.strictEqual(sent.custom_instructions, "Draft instructions");
    assert.strictEqual(sent.llm_id, "1");
    assert
      .dom(".spam-test-modal__verdict")
      .hasText(i18n("discourse_ai.spam.test_modal.spam"));
    assert
      .dom(".spam-test-modal__info-box--reason")
      .includesText("Sells watches");
  });

  // parity: plugin-ai.spam.models
  test("saves the chosen LLM and decision model", async function (assert) {
    let sent;
    pretender.put(SPAM_URL, (request) => {
      sent = parsePostData(request.requestBody);
      return response({});
    });
    const spam = model({
      available_llms: [
        { id: 1, name: "Fast chat" },
        { id: 2, name: "Smart chat" },
      ],
      available_decision_models: [{ id: 5, name: "Spam classifier" }],
    });
    await render(<template><AiSpam @model={{spam}} /></template>);

    const llms = selectKit(".ai-spam__llm-selector");
    await llms.expand();
    await llms.selectRowByValue(2);
    const decisionModels = selectKit(".ai-spam__decision-model-selector");
    await decisionModels.expand();
    await decisionModels.selectRowByValue(5);
    await click(".ai-spam__instructions-save");

    assert.strictEqual(sent.llm_model_id, "2");
    assert.strictEqual(sent.decision_model_id, "5");
  });

  // parity: plugin-ai.spam.enable.first-llm
  test("enabling without a chosen LLM saves the first one", async function (assert) {
    const sent = [];
    pretender.put(SPAM_URL, (request) => {
      const data = parsePostData(request.requestBody);
      sent.push(data);
      return response({ is_enabled: data.is_enabled === "true" });
    });
    const spam = model({ is_enabled: false, llm_id: null });
    await render(<template><AiSpam @model={{spam}} /></template>);

    await click(TOGGLE);
    await click(TOGGLE);

    assert.deepEqual(sent, [
      { is_enabled: "true", llm_model_id: "1" },
      { is_enabled: "false" },
    ]);
  });

  // parity: plugin-ai.spam.enable.refused
  test("the switch goes back when enabling is refused", async function (assert) {
    pretender.put(SPAM_URL, () =>
      response(422, { errors: ["Pick another model"] })
    );
    const spam = model({ is_enabled: false });
    await render(
      <template><DialogHolder /><AiSpam @model={{spam}} /></template>
    );

    await click(TOGGLE);

    assert.dom(".dialog-body").includesText("Pick another model");
    assert.dom(TOGGLE).hasAria("checked", "false");
  });
});

const LLM = ".ai-spam__llm-selector";
const DECISION_MODEL = ".ai-spam__decision-model-selector";
const AGENT = ".ai-spam__agent-selector";

module(
  "Integration | Component | AiSpam | new select controls",
  function (hooks) {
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
      const spam = {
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

      await render(<template><AiSpam @model={{spam}} /></template>);

      assert.dom("#ai-spam-llm-label").hasText("Select LLM");
      assert
        .dom(dSelect(LLM).combobox())
        .hasAria("labelledby", "ai-spam-llm-label");
      assert
        .dom(dSelect(DECISION_MODEL).combobox())
        .hasAria("label", "Select decision model");
      assert.dom("#ai-spam-agent-label").hasText("Select agent");
      assert
        .dom(dSelect(AGENT).combobox())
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

      await dSelect(LLM).clear();

      assert.dom(AGENT).doesNotExist("the agent needs a language model");

      await click(".ai-spam__instructions-save");

      assert.strictEqual(saved.llm_model_id, "");
    });
  }
);
