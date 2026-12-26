import { click, findAll, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DialogHolder from "discourse/dialog-holder/components/dialog-holder";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";
import AiLlmEditorForm from "discourse/plugins/discourse-ai/discourse/components/ai-llm-editor-form";

const LLM_URL = "/admin/plugins/discourse-ai/ai-llms/1.json";
const TEST_URL = "/admin/plugins/discourse-ai/ai-llms/test.json";
const DELETE_BUTTON = ".form-kit__actions .btn-danger";
const TEST_BUTTON = ".form-kit__actions .btn-default";
const FAILURE = ".ai-llm-editor-tests__failure";

module("Integration | Component | AiLlmEditorForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.transitionTo = sinon.stub(
      this.owner.lookup("service:router"),
      "transitionTo"
    );
    this.renderEditor = async (attributes = {}) => {
      pretender.get("/admin/plugins/discourse-ai/ai-llms", () =>
        response({
          ai_llms: [
            {
              id: 1,
              display_name: "Fast chat",
              name: "fast-chat",
              provider: "open_ai",
              tokenizer: "Tokenizer",
              max_prompt_tokens: 1000,
              url: "https://llm.example.com",
              ai_secret_id: 5,
              provider_params: {},
              llm_quotas: [],
              ...attributes,
            },
          ],
          meta: {
            providers: ["open_ai"],
            tokenizers: [{ id: "Tokenizer", name: "Tokenizer" }],
            presets: [],
            provider_params: {},
            ai_secrets: [{ id: 5, name: "Key" }],
          },
        })
      );
      const llms = await this.owner.lookup("service:store").findAll("ai-llm");
      const model = llms.content[0];
      await render(
        <template>
          <DialogHolder />
          <AiLlmEditorForm @llms={{llms}} @model={{model}} />
        </template>
      );
    };
    this.previewDeletion = (preview) =>
      pretender.get("/admin/plugins/discourse-ai/ai-llms/1/deletion.json", () =>
        response(preview)
      );
    this.recordDeletion = () => {
      const record = (request) => {
        this.deletion = parsePostData(request.requestBody ?? "");
        return response({});
      };
      pretender.delete(LLM_URL, record);
      pretender.delete(LLM_URL.replace(".json", ""), record);
    };
  });

  // parity: plugin-ai.llms.edit.in-use
  test("warns what depends on the model", async function (assert) {
    await this.renderEditor({
      used_by: [{ type: "ai_spam", id: 1 }, { type: "ai_bot" }],
    });

    assert
      .dom(".form-kit__alert-message")
      .includesText(i18n("discourse_ai.llms.usage.ai_spam"));
  });

  // parity: plugin-ai.llms.edit.save-refused
  test("shows why the model wasn't saved and keeps the draft", async function (assert) {
    pretender.put(LLM_URL.replace(".json", ""), () =>
      response(422, { errors: ["URL is internal"] })
    );
    await this.renderEditor();

    await formKit().field("display_name").fillIn("Draft name");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("URL is internal");
    assert.form().field("display_name").hasValue("Draft name");
  });

  test("a saved change lets the switches that needed it turn on", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { ai_post_image_captions_enabled: false };
    toggles.needsSetupReasons = {
      ai_post_image_captions_enabled: "No vision.",
    };
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: {} })
    );
    pretender.put(LLM_URL.replace(".json", ""), () => response({}));
    await this.renderEditor();

    await formKit().field("display_name").fillIn("Sees images");
    await formKit().submit();

    assert.strictEqual(
      toggles.needsSetup("ai_post_image_captions_enabled"),
      undefined
    );
  });

  // parity: plugin-ai.llms.test.draft
  test("tests the values in the form, saved or not", async function (assert) {
    let sent;
    pretender.post(TEST_URL, (request) => {
      sent = parsePostData(request.requestBody);
      return response({ success: true });
    });
    await this.renderEditor();

    await formKit().field("name").fillIn("draft-model");
    await click(TEST_BUTTON);

    assert.strictEqual(sent.ai_llm.name, "draft-model");
    assert.dom(".ai-llm-editor-tests__success").exists();
  });

  // parity: plugin-ai.llms.test.failure
  test("tells which kind of request a failed test made", async function (assert) {
    pretender.post(TEST_URL, () =>
      response({ success: false, error: "Timeout", failed_mode: "streaming" })
    );
    await this.renderEditor();

    await click(TEST_BUTTON);
    assert
      .dom(FAILURE)
      .hasText(
        i18n("discourse_ai.llms.tests.failure_streaming", { error: "Timeout" })
      );

    pretender.post(TEST_URL, () =>
      response({ success: false, error: "No such model" })
    );
    await click(TEST_BUTTON);
    assert
      .dom(FAILURE)
      .hasText(
        i18n("discourse_ai.llms.tests.failure", { error: "No such model" })
      );
  });

  // parity: plugin-ai.llms.test.invalid
  test("lists what to fix before the model can be tested", async function (assert) {
    pretender.post(TEST_URL, () =>
      response({
        success: false,
        validation_errors: ["Name can't be blank", "URL is invalid"],
      })
    );
    await this.renderEditor();

    await click(TEST_BUTTON);

    assert
      .dom(FAILURE)
      .includesText(i18n("discourse_ai.llms.tests.invalid_config"));
    assert.deepEqual(
      findAll(`${FAILURE} li`).map((item) => item.textContent.trim()),
      ["Name can't be blank", "URL is invalid"]
    );
  });

  // parity: plugin-ai.llms.delete.confirm
  test("deletes an unused model once confirmed", async function (assert) {
    this.previewDeletion({ agent_names: [], clear_site_default: false });
    this.recordDeletion();
    await this.renderEditor();

    await click(DELETE_BUTTON);
    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.llms.confirm_delete"));
    assert.strictEqual(this.deletion, undefined, "waits for the answer");

    await click(".dialog-footer .btn-danger");
    assert.deepEqual(this.deletion, {});
    assert.true(
      this.transitionTo.calledOnceWith(
        "adminPlugins.show.discourse-ai-models.index"
      )
    );
  });

  // parity: plugin-ai.llms.delete.reassign
  test("names the agents a deletion switches to another model", async function (assert) {
    this.previewDeletion({
      agent_names: ["Researcher", "Writer"],
      clear_site_default: true,
    });
    this.recordDeletion();
    await this.renderEditor();

    await click(DELETE_BUTTON);
    assert.deepEqual(
      findAll(".dialog-body li").map((item) => item.textContent.trim()),
      ["Researcher", "Writer"]
    );
    assert
      .dom(".dialog-body")
      .includesText(i18n("discourse_ai.llms.confirm_clear_default"));

    await click(".dialog-footer .btn-danger");
    assert.deepEqual(this.deletion, {
      reassign_agents: "true",
      clear_site_default: "true",
    });
  });

  // parity: plugin-ai.llms.delete.site-default
  test("says when a deletion clears the site's default model", async function (assert) {
    const toggles = this.owner.lookup("service:admin-feature-toggles");
    toggles.values = { ai_helper_enabled: false };
    pretender.get("/admin/features/setup.json", () =>
      response({ needs_setup: { ai_helper_enabled: "Choose a model." } })
    );
    this.previewDeletion({ agent_names: [], clear_site_default: true });
    this.recordDeletion();
    await this.renderEditor();

    await click(DELETE_BUTTON);
    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.llms.confirm_clear_default"));

    await click(".dialog-footer .btn-danger");
    assert.deepEqual(this.deletion, {
      reassign_agents: "false",
      clear_site_default: "true",
    });
    assert.strictEqual(
      toggles.needsSetup("ai_helper_enabled"),
      "Choose a model.",
      "features that need the default model say so"
    );
  });

  // parity: plugin-ai.llms.delete.refused
  test("shows why the model wasn't deleted", async function (assert) {
    this.previewDeletion({ agent_names: [], clear_site_default: false });
    pretender.delete(LLM_URL.replace(".json", ""), () =>
      response(409, { errors: ["Used by Spam"] })
    );
    await this.renderEditor();

    await click(DELETE_BUTTON);
    await click(".dialog-footer .btn-danger");

    assert.dom(".dialog-body").includesText("Used by Spam");
    assert.true(this.transitionTo.notCalled, "stays on the page");
  });
});
