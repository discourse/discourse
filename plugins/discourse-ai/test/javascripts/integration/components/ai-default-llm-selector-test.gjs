import { render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import AiDefaultLlmSelector from "discourse/plugins/discourse-ai/discourse/components/ai-default-llm-selector";

module("Integration | Component | AiDefaultLlmSelector", function (hooks) {
  setupRenderingTest(hooks);

  let requests;
  let value;

  hooks.beforeEach(function () {
    requests = [];
    value = "";
    pretender.get("/admin/config/site_settings.json", (request) => {
      requests.push(request.queryParams);
      return response({
        site_settings: [
          {
            setting: "ai_default_llm_model",
            value,
            default: "",
            type: "enum",
            valid_values: [
              { name: "GPT-5", value: 1 },
              { name: "Claude", value: 2 },
            ],
          },
        ],
      });
    });
  });

  test("asks for the setting and its models once", async function (assert) {
    pretender.get("/admin/plugins/discourse-ai/ai-llms.json", () => {
      requests.push("ai-llms.json");
      return response({ ai_llms: [] });
    });

    await render(<template><AiDefaultLlmSelector /></template>);

    assert.deepEqual(requests, [
      { plugin: "discourse-ai", filter_names: ["ai_default_llm_model"] },
    ]);
  });

  test("renders dropdown with None option and models", async function (assert) {
    await render(<template><AiDefaultLlmSelector /></template>);

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();

    assert.strictEqual(selector.rows().length, 3, "shows None plus two models");
    assert.strictEqual(
      selector.rowByIndex(0).name(),
      "None",
      "first option is None"
    );
    assert.strictEqual(
      selector.rowByIndex(1).name(),
      "Claude",
      "the models are in order of name"
    );
    assert.strictEqual(
      selector.rowByIndex(2).name(),
      "GPT-5",
      "the models are in order of name"
    );
  });

  test("displays None when value is empty", async function (assert) {
    await render(<template><AiDefaultLlmSelector /></template>);

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");

    assert.strictEqual(
      selector.header().value(),
      "none",
      "None is selected when value is empty"
    );
    assert.strictEqual(selector.header().label(), "None", "displays None text");
  });

  test("displays selected model when value is set", async function (assert) {
    value = "1";

    await render(<template><AiDefaultLlmSelector /></template>);

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");

    assert.strictEqual(selector.header().value(), "1", "model ID is selected");
    assert.strictEqual(
      selector.header().label(),
      "GPT-5",
      "displays model name"
    );
  });

  test("saves empty string when None is selected", async function (assert) {
    let savedValue = null;

    pretender.put("/admin/site_settings/ai_default_llm_model", (request) => {
      const params = new URLSearchParams(request.requestBody);
      savedValue = params.get("ai_default_llm_model");
      return response({});
    });

    await render(<template><AiDefaultLlmSelector /></template>);

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();
    await selector.selectRowByValue("none");
    await settled();

    assert.strictEqual(
      savedValue,
      "",
      "saves empty string to backend when None selected"
    );
  });

  test("saves model ID when model is selected", async function (assert) {
    let savedValue = null;

    pretender.put("/admin/site_settings/ai_default_llm_model", (request) => {
      const params = new URLSearchParams(request.requestBody);
      savedValue = params.get("ai_default_llm_model");
      return response({});
    });

    await render(<template><AiDefaultLlmSelector /></template>);

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();
    await selector.selectRowByValue("1");
    await settled();

    assert.strictEqual(savedValue, "1", "saves model ID to backend");
  });

  test("invokes @onChange after a successful save", async function (assert) {
    pretender.put("/admin/site_settings/ai_default_llm_model", () => {
      return response({});
    });

    let onChangeCalls = 0;
    const onChange = () => {
      onChangeCalls += 1;
    };

    await render(
      <template><AiDefaultLlmSelector @onChange={{onChange}} /></template>
    );

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();
    await selector.selectRowByValue("1");
    await settled();

    assert.strictEqual(onChangeCalls, 1, "calls @onChange once after save");
  });

  test("does not roll back the selection when @onChange fails after save", async function (assert) {
    pretender.put("/admin/site_settings/ai_default_llm_model", () => {
      return response({});
    });

    const onChange = () => {
      throw { responseJSON: { errors: ["Refresh failed"] } };
    };

    await render(
      <template><AiDefaultLlmSelector @onChange={{onChange}} /></template>
    );

    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();
    await selector.selectRowByValue("1");
    await settled();

    assert.strictEqual(
      selector.header().value(),
      "1",
      "keeps the saved selection even when the follow-up refresh fails"
    );
  });

  test("holds and saves a model with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    value = "1";
    const saved = [];
    pretender.put("/admin/site_settings/ai_default_llm_model", (request) => {
      saved.push(
        new URLSearchParams(request.requestBody).get("ai_default_llm_model")
      );
      return response({});
    });
    const selector = ".ai-configure-default-llm__setting .d-select";

    await render(<template><AiDefaultLlmSelector /></template>);

    assert.dom("#ai-default-llm-title").hasText("Default language model");
    assert
      .dom(dSelect(selector).combobox())
      .hasAria("labelledby", "ai-default-llm-title");
    assert.dSelect(selector).hasLabel("GPT-5");

    await dSelect(selector).select("2");
    await dSelect(selector).clear();

    assert.deepEqual(saved, ["2", ""], "none is saved as an empty setting");
    assert.dSelect(selector).hasPlaceholder("None");
  });

  test("doesn't claim there is no model while the setting loads", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const setting = Promise.withResolvers();
    pretender.get("/admin/config/site_settings.json", () => setting.promise);
    const selector = ".ai-configure-default-llm__setting .d-select";

    const rendered = render(<template><AiDefaultLlmSelector /></template>);
    await waitFor(selector);

    assert.dSelect(selector).isDisabled();
    assert.dSelect(selector).hasPlaceholder(i18n("select_placeholder"));

    setting.resolve(response({ site_settings: [{ value: "" }] }));
    await rendered;

    assert.dSelect(selector).hasPlaceholder("None");
  });

  test("asks again which features still need setup", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { ai_helper_enabled: false };
    toggles.needsSetupReasons = { ai_helper_enabled: "Choose a model." };
    pretender.put("/admin/site_settings/ai_default_llm_model", () =>
      response({})
    );
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: {} })
    );

    await render(<template><AiDefaultLlmSelector /></template>);
    const selector = selectKit(".ai-configure-default-llm__setting .combo-box");
    await selector.expand();
    await selector.selectRowByValue("1");

    assert.strictEqual(toggles.needsSetup("ai_helper_enabled"), undefined);
  });
});
