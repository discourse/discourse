import { getOwner } from "@ember/owner";
import { click, fillIn, find, render, waitUntil } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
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

  test("saves a new tool using the name and description supplied once", async function (assert) {
    Object.assign(model, {
      name: "",
      tool_name: "",
      description: "",
      summary: "",
    });
    await renderForm(true);

    await fillIn('[name="name"]', "Find Forum Topics");
    await fillIn('[name="summary"]', "Find recent topics in a category.");
    await click(".ai-tool-editor__save");

    const saved = model.save.firstCall.args[0];
    assert.strictEqual(saved.tool_name, "find_forum_topics");
    assert.strictEqual(saved.description, saved.summary);
  });

  test("checks the provider-compatible generated name for collisions", async function (assert) {
    Object.assign(model, { name: "", tool_name: "" });
    const suffix = "a".repeat(65);
    const taken = "_2fa_" + suffix.slice(0, 59);
    await renderForm(true, {}, [{ id: 2, tool_name: taken }]);

    await fillIn('[name="name"]', "2FA " + suffix);
    await click(".ai-tool-editor__save");

    assert.true(model.save.notCalled);
    assert
      .dom('[name="generate_tool_name"]')
      .hasAttribute("aria-invalid", "true");

    await fillIn('[name="name"]', "3FA " + suffix);
    await click(".ai-tool-editor__save");

    assert.strictEqual(
      model.save.firstCall.args[0].tool_name,
      "_3fa_" + suffix.slice(0, 59)
    );
  });

  test("can give a legacy tool with a non-ASCII name an identifier", async function (assert) {
    Object.assign(model, { name: "検索", tool_name: "" });
    await renderForm();

    assert.dom('[name="generate_tool_name"]').isNotChecked();
    await fillIn('[name="tool_name"]', "search_topics");
    await click(".ai-tool-editor__save");

    assert.strictEqual(model.save.firstCall.args[0].tool_name, "search_topics");
  });

  test("keeps a legacy digit-leading identifier supplied by the display name", async function (assert) {
    Object.assign(model, { name: "2fa_lookup", tool_name: "" });
    await renderForm();

    await fillIn('[name="name"]', "Account lookup");
    await click(".ai-tool-editor__save");

    assert.strictEqual(model.save.firstCall.args[0].tool_name, "2fa_lookup");
  });

  test("shows a validation error when generation produces a reserved tool name", async function (assert) {
    Object.assign(model, { name: "", tool_name: "" });
    await renderForm(true, { reserved_tool_names: ["view_image"] });

    await fillIn('[name="name"]', "View image");
    await click(".ai-tool-editor__save");

    assert.true(model.save.notCalled);
    assert
      .dom('[name="generate_tool_name"]')
      .hasAttribute("aria-invalid", "true");

    await click('[name="generate_tool_name"]');
    await fillIn('[name="tool_name"]', "describe_image");
    await click(".ai-tool-editor__save");

    assert.strictEqual(
      model.save.firstCall.args[0].tool_name,
      "describe_image"
    );
  });

  test("can edit a legacy tool whose display name already supplies the reserved identifier", async function (assert) {
    Object.assign(model, { name: "view_image", tool_name: "" });
    await renderForm(false, { reserved_tool_names: ["view_image"] });

    await fillIn('[name="summary"]', "Updated summary");
    await click(".ai-tool-editor__save");

    assert.true(model.save.calledOnce);
    assert.strictEqual(model.save.firstCall.args[0].tool_name, "view_image");
  });

  test("copies the current name and description when a preset first uses separate values", async function (assert) {
    model.description = model.summary;
    await renderForm(true);

    await fillIn('[name="name"]', "Local Weather");
    await fillIn('[name="summary"]', "Find local weather.");
    await click('[name="generate_tool_name"]');
    await click('[name="use_shared_description"]');
    await click(".ai-tool-editor__save");

    const saved = model.save.firstCall.args[0];
    assert.strictEqual(saved.tool_name, "local_weather");
    assert.strictEqual(saved.description, "Find local weather.");
  });

  test("keeps separate agent values when sharing is turned on and back off", async function (assert) {
    model.tool_name = "lookup_weather";
    await renderForm();

    for (const name of ["generate_tool_name", "use_shared_description"]) {
      await click(`[name="${name}"]`);
      await click(`[name="${name}"]`);
    }
    await click(".ai-tool-editor__save");

    const saved = model.save.firstCall.args[0];
    assert.strictEqual(saved.tool_name, model.tool_name);
    assert.strictEqual(saved.description, model.description);
  });

  test("keeps an existing array parameter without an item type when saving edits", async function (assert) {
    model.parameters = [
      { name: "values", description: "Values to process", type: "array" },
    ];
    await renderForm();

    await fillIn('[name="summary"]', "Find local weather.");
    await click(".ai-tool-editor__save");

    assert.deepEqual(model.save.firstCall.args[0].parameters, model.parameters);
  });

  test("runs a test with an allowed value that matches the select placeholder value", async function (assert) {
    const allowedValue = "__NONE__";
    model.parameters = [
      {
        name: "choice",
        type: "string",
        description: "Value to return",
        required: true,
        enum: [allowedValue],
      },
    ];
    pretender.post(
      "/admin/plugins/discourse-ai/ai-tools/test.json",
      (request) => {
        assert.deepEqual(JSON.parse(request.requestBody).parameters, {
          choice: allowedValue,
        });
        return response({ output: "Finished" });
      }
    );
    await renderForm(true);

    await click('[aria-label="Tool editor"] .btn:nth-child(2)');
    const fieldName = "arg_0";
    const form = formKit(".ai-tool-editor__test form");
    const option = [...find(`select[name="${fieldName}"]`).options].find(
      (entry) => entry.label.trim() === allowedValue
    );
    await form.field(fieldName).select(option.value);
    await form.submit();

    assert.dom(".ai-tool-editor__test [role=status]").hasText('"Finished"');
  });

  test("sends an explicit empty string and omits a separate optional string", async function (assert) {
    model.parameters = [
      {
        name: "title",
        type: "string",
        description: "New title",
        required: true,
      },
      { name: "summary", type: "string", description: "New summary" },
    ];
    pretender.post(
      "/admin/plugins/discourse-ai/ai-tools/test.json",
      (request) => {
        assert.deepEqual(JSON.parse(request.requestBody).parameters, {
          title: "",
        });
        return response({ output: "Finished" });
      }
    );
    await renderForm(true);

    await click('[aria-label="Tool editor"] .btn:nth-child(2)');
    await click('input[name="empty_arg_0"]');
    await formKit(".ai-tool-editor__test form").submit();

    assert.dom(".ai-tool-editor__test [role=status]").hasText('"Finished"');
  });

  test("tests a typed array without splitting a multiline item", async function (assert) {
    const excerpt = "First line\nSecond line";
    model.parameters = [
      {
        name: "excerpts",
        type: "array",
        item_type: "string",
        description: "Text excerpts",
        required: true,
      },
    ];
    pretender.post(
      "/admin/plugins/discourse-ai/ai-tools/test.json",
      (request) => {
        assert.deepEqual(JSON.parse(request.requestBody).parameters, {
          excerpts: [excerpt],
        });
        return response({ output: "Finished" });
      }
    );
    await renderForm(true);

    await click('[aria-label="Tool editor"] .btn:nth-child(2)');
    const form = formKit(".ai-tool-editor__test form");
    await fillIn('textarea[name="arg_0"]', JSON.stringify([excerpt], null, 2));
    await form.submit();

    assert.dom(".ai-tool-editor__test [role=status]").hasText('"Finished"');
  });

  test("opens the requested credential from a failed test and keeps the previous edit", async function (assert) {
    model.secret_contracts = [
      { alias: "weather_api", ai_secret_id: 1 },
      { alias: "fallback_api" },
    ];
    pretender.post("/admin/plugins/discourse-ai/ai-tools/test.json", () =>
      response(422, { errors: ["Missing credential: fallback_api"] })
    );
    await renderForm();

    const rows = ".ai-tool-editor__credential";
    const aliasInput = `${rows} input[type="text"]`;
    await click(`${rows}:first-child button`);
    await fillIn(aliasInput, "draft-api");
    const done = `${rows}:first-child .ai-tool-editor__resource-actions .btn-default`;
    await click(done);
    await click(done);
    assert
      .dom(`${rows}:first-child .form-kit__errors`)
      .hasText("Use 1 to 100 letters, numbers, or underscores.");

    await click('[aria-label="Tool editor"] .btn:nth-child(2)');
    await formKit(".ai-tool-editor__test form").submit();
    const chooseCredential = ".ai-tool-editor__test-error button";
    assert.dom(chooseCredential).hasText("Choose credential for fallback_api");
    await click(chooseCredential);

    assert.dom(aliasInput).hasValue("fallback_api");
    assert.dom(aliasInput).doesNotHaveAttribute("aria-invalid", "true");
    assert.dom(`${rows}:first-child code`).hasText("draft-api");

    await click(".ai-tool-editor__save");
    assert.true(model.save.notCalled);
    assert
      .dom(aliasInput)
      .hasValue("draft-api")
      .hasAttribute("aria-invalid", "true");
    assert.dom(`${rows}:first-child > p[role="alert"]`).doesNotExist();

    await fillIn(aliasInput, "draft_api");
    await click(".ai-tool-editor__save");
    assert.deepEqual(model.save.firstCall.args[0].secret_contracts, [
      { alias: "draft_api" },
      { alias: "fallback_api" },
    ]);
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
