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
import AiToolTest from "discourse/plugins/discourse-ai/discourse/components/ai-tool-test";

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

  test("blocks a conflicting generated name until the user enters a different tool name", async function (assert) {
    Object.assign(model, {
      name: "",
      tool_name: "",
      description: "",
      summary: "",
    });
    await renderForm(true, {}, [{ id: 2, tool_name: "find_topics" }]);

    const generate = '[name="generate_tool_name"]';
    const toolName = '[name="tool_name"]';
    assert.dom(generate).isChecked();
    assert.dom(toolName).doesNotExist();

    await fillIn('[name="name"]', "Find Topics");
    await triggerEvent('[name="name"]', "blur");
    assert.dom(generate).hasAttribute("aria-invalid", "true");
    await fillIn('[name="summary"]', "Find recent topics.");
    await click(".ai-tool-editor__save");
    assert.true(model.save.notCalled);

    await click(generate);
    assert.dom(toolName).hasValue("find_topics");
    await fillIn(toolName, "find_forum_topics");
    await fillIn('[name="name"]', "Find Forum Topics");
    await triggerEvent('[name="name"]', "blur");
    await click(".ai-tool-editor__save");

    const saved = model.save.firstCall.args[0];
    assert.strictEqual(saved.tool_name, "find_forum_topics");
    assert.false(Object.hasOwn(saved, "generate_tool_name"));
    assert.strictEqual(saved.description, saved.summary);
  });

  test("keeps a legacy tool name when its display name changes", async function (assert) {
    await renderForm();
    await fillIn('[name="name"]', "Local weather");
    await triggerEvent('[name="name"]', "blur");
    await click(".ai-tool-editor__save");

    assert.strictEqual(model.save.firstCall.args[0].tool_name, "weather");
  });

  test("tests array inputs with the saved item type", async function (assert) {
    Object.assign(model, {
      id: 1,
      parameters: [{ name: "scores", type: "array", item_type: "number" }],
    });
    const requests = [];
    pretender.post(
      "/admin/plugins/discourse-ai/ai-tools/1/test.json",
      (request) => {
        requests.push(JSON.parse(request.requestBody).parameters);
        return response({ output: 3 });
      }
    );

    await render(<template><AiToolTest @tool={{model}} /></template>);
    const input = '[name="parameter_0"]';
    const run = ".ai-tool-editor__test button[type=submit]";

    await fillIn(input, '["1", "2"]');
    await click(run);
    assert.dom(input).hasAttribute("aria-invalid", "true");
    assert.deepEqual(requests, []);

    await fillIn(input, "[1, 2]");
    await click(run);
    assert.deepEqual(requests, [{ scores: [1, 2] }]);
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
