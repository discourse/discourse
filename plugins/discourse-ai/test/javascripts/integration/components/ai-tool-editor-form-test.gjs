import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  render,
  triggerEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { createFile } from "discourse/tests/helpers/qunit-helpers";
import AiToolEditorForm from "discourse/plugins/discourse-ai/discourse/components/ai-tool-editor-form";

const ROWS = ".rag-uploader__uploads-list tr";

let model;

function renderForm(isNew = false, settings, otherTools = []) {
  const tools = { content: [model, ...otherTools] };

  return render(
    <template>
      <AiToolEditorForm
        @editingModel={{model}}
        @isNew={{isNew}}
        @model={{model}}
        @settings={{settings}}
        @tools={{tools}}
      />
    </template>
  );
}

module("Integration | Component | AiToolEditorForm", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.siteSettings.ai_embeddings_enabled = true;
    sinon.stub(getOwner(this).lookup("service:router"), "replaceWith");

    model = {
      name: "Weather",
      tool_name: "weather",
      description: "Looks up the weather",
      summary: "Weather lookup",
      script: "function invoke(params) { return 1; }",
      rag_uploads: [
        { id: 1, original_filename: "first.txt" },
        { id: 2, original_filename: "second.md" },
      ],
      save: sinon.stub().resolves(),
    };
  });

  test("suggests a name once, then blocks a conflicting tool name", async function (assert) {
    Object.assign(model, {
      name: "",
      tool_name: "",
      description: "",
      summary: "",
    });
    await renderForm(true, {}, [{ id: 2, tool_name: "find_topics" }]);

    await fillIn('[name="name"]', "Find Topics");
    await triggerEvent('[name="name"]', "blur");
    assert.dom('[name="tool_name"]').hasValue("find_topics");
    assert.dom('[name="tool_name"]').hasAttribute("aria-invalid", "true");
    await fillIn('[name="summary"]', "Find recent topics.");
    await click(".ai-tool-editor__save");
    assert.true(model.save.notCalled);
    assert.dom('[name="tool_name"]').hasAttribute("aria-invalid", "true");

    await fillIn('[name="tool_name"]', "find_forum_topics");
    await fillIn('[name="name"]', "Find Forum Topics");
    await triggerEvent('[name="name"]', "blur");
    await click(".ai-tool-editor__save");

    const saved = model.save.firstCall.args[0];
    assert.strictEqual(saved.tool_name, "find_forum_topics");
    assert.strictEqual(saved.description, saved.summary);
  });

  test("keeps a legacy tool name when its display name changes", async function (assert) {
    await renderForm();
    await fillIn('[name="name"]', "Local weather");
    await triggerEvent('[name="name"]', "blur");
    await click(".ai-tool-editor__save");

    assert.strictEqual(model.save.firstCall.args[0].tool_name, "weather");
  });

  test("keeps the other uploads when one is removed", async function (assert) {
    await renderForm();

    await click(`${ROWS}:first-child .btn-flat`);
    await click(".ai-tool-editor__save");

    assert.deepEqual(
      model.save.firstCall.args[0].rag_uploads.map((upload) => upload.id),
      [2],
      "submits the remaining upload"
    );
  });

  test("submits each upload once after a new one finishes", async function (assert) {
    pretender.post(
      "/admin/plugins/discourse-ai/rag-document-fragments/files/upload.json",
      () => response({ upload: { id: 3, original_filename: "third.txt" } })
    );
    await renderForm();

    getOwner(this)
      .lookup("service:app-events")
      .trigger("upload-mixin:discourse-ai-rag-uploader:add-files", [
        createFile("third.txt", "text/plain"),
      ]);
    await waitUntil(
      () => find(`${ROWS}:nth-child(3)`) && !find(".rag-uploader .spinner")
    );
    await click(".ai-tool-editor__save");

    assert.deepEqual(
      model.save.firstCall.args[0].rag_uploads.map((upload) => upload.id),
      [1, 2, 3],
      "submits each upload once"
    );
  });
});
