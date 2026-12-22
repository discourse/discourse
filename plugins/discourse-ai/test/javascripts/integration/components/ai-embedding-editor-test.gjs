import { click, render } from "@ember/test-helpers";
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
import AiEmbeddingEditor from "discourse/plugins/discourse-ai/discourse/components/ai-embedding-editor";

const EMBEDDINGS_URL = "/admin/plugins/discourse-ai/ai-embeddings";
const DELETE_BUTTON = ".ai-embedding-editor__delete";
const TEST_BUTTON = ".ai-embedding-editor__test";

const VECTORS = {
  display_name: "Vectors",
  provider: "open_ai",
  url: "https://embeddings.example.com",
  tokenizer_class: "Tokenizer",
  dimensions: 1024,
  max_sequence_length: 512,
  pg_function: "<#>",
};

module("Integration | Component | AiEmbeddingEditor", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.transitionTo = sinon.stub(
      this.owner.lookup("service:router"),
      "transitionTo"
    );
    this.renderEditor = async ({ isNew = false } = {}) => {
      pretender.get(EMBEDDINGS_URL, () =>
        response({
          ai_embeddings: [{ id: 1, ...VECTORS }],
          meta: {
            providers: ["open_ai"],
            distance_functions: ["<#>"],
            tokenizers: [{ id: "Tokenizer", name: "Tokenizer" }],
            presets: [{ preset_id: "vectors", ...VECTORS }],
            provider_params: {},
            ai_secrets: [],
          },
        })
      );
      const store = this.owner.lookup("service:store");
      const embeddings = await store.findAll("ai-embedding");
      const model = isNew
        ? store.createRecord("ai-embedding")
        : embeddings.content[0];
      await render(
        <template>
          <DialogHolder />
          <AiEmbeddingEditor @embeddings={{embeddings}} @model={{model}} />
        </template>
      );
    };
  });

  // parity: plugin-ai.embeddings.new.back
  test("Back returns from a new model's form to the templates", async function (assert) {
    await this.renderEditor({ isNew: true });

    await click("[data-preset-id='vectors'] .btn");
    assert.form().field("display_name").hasValue("Vectors");

    await click(".back-button");
    assert.dom(".ai-embedding-editor").doesNotExist();
    assert.dom("[data-preset-id='vectors']").exists();
  });

  // parity: plugin-ai.embeddings.new.test
  test("tests a new model before it's saved", async function (assert) {
    let sent;
    pretender.post(`${EMBEDDINGS_URL}/test.json`, (request) => {
      sent = parsePostData(request.requestBody).ai_embedding;
      return response({ success: true });
    });
    await this.renderEditor({ isNew: true });

    await click("[data-preset-id='vectors'] .btn");
    await formKit().field("url").fillIn("https://draft.example.com");
    await click(TEST_BUTTON);

    assert.strictEqual(sent.url, "https://draft.example.com");
    assert.strictEqual(sent.dimensions, "1024");
    assert.dom(".ai-embedding-editor-tests__success").exists();
  });

  // parity: plugin-ai.embeddings.test.failure
  test("shows why a test failed", async function (assert) {
    pretender.post(`${EMBEDDINGS_URL}/test.json`, () =>
      response({ success: false, error: "Wrong key" })
    );
    await this.renderEditor();

    await click(TEST_BUTTON);

    assert
      .dom(".ai-embedding-editor-tests__failure")
      .hasText(i18n("discourse_ai.llms.tests.failure", { error: "Wrong key" }));
  });

  // parity: plugin-ai.embeddings.edit.save-refused
  test("shows why the model wasn't saved and keeps the draft", async function (assert) {
    pretender.put(`${EMBEDDINGS_URL}/1`, () =>
      response(422, { errors: ["URL is internal"] })
    );
    await this.renderEditor();

    await formKit().field("display_name").fillIn("Draft name");
    await formKit().submit();

    assert.dom(".dialog-body").includesText("URL is internal");
    assert.form().field("display_name").hasValue("Draft name");
  });

  // parity: plugin-ai.embeddings.delete.confirm
  test("deletes the model once confirmed", async function (assert) {
    pretender.delete(`${EMBEDDINGS_URL}/1`, () => {
      assert.step("deleted");
      return response({});
    });
    await this.renderEditor();

    await click(DELETE_BUTTON);
    assert
      .dom(".dialog-body")
      .hasText(i18n("discourse_ai.embeddings.confirm_delete"));
    assert.verifySteps([], "waits for the answer");

    await click(".dialog-footer .btn-primary");
    assert.verifySteps(["deleted"]);
    assert.true(
      this.transitionTo.calledOnceWith(
        "adminPlugins.show.discourse-ai-models.index"
      )
    );
  });

  // parity: plugin-ai.embeddings.delete.refused
  test("shows why the model wasn't deleted", async function (assert) {
    pretender.delete(`${EMBEDDINGS_URL}/1`, () =>
      response(409, { errors: ["This model is in use"] })
    );
    await this.renderEditor();

    await click(DELETE_BUTTON);
    await click(".dialog-footer .btn-primary");

    assert.dom(".dialog-body").includesText("This model is in use");
    assert.true(this.transitionTo.notCalled, "stays on the page");
  });
});
