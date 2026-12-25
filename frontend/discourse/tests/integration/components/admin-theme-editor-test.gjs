import { trackedObject } from "@ember/reactive/collections";
import { render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminThemeEditor from "discourse/admin/components/admin-theme-editor";
import {
  codeEditorValue,
  fillInCodeEditor,
} from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

function createTheme(owner, themeFields) {
  return owner.lookup("service:store").createRecord("theme", {
    id: 1,
    name: "Theme",
    theme_fields: themeFields,
  });
}

module("Integration | Component | AdminThemeEditor", function (hooks) {
  setupRenderingTest(hooks);

  test("warns about color variables as they are typed", async function (assert) {
    const theme = createTheme(this.owner, [
      { target: "common", name: "scss", value: "a {}" },
    ]);

    await render(
      <template>
        <AdminThemeEditor
          @currentTargetName="common"
          @fieldName="scss"
          @theme={{theme}}
        />
      </template>
    );
    await waitFor(".code-editor .codemirror-editor");
    assert.dom(".field-warning").doesNotExist();

    await fillInCodeEditor(".code-editor", "a { color: $primary; }");

    assert.dom(".field-warning").exists("shows the warning");
    assert.strictEqual(
      theme.getField("common", "scss"),
      "a { color: $primary; }",
      "saves the edit to the theme"
    );
  });

  test("keeps the inline warning when replacing a stylesheet at the same offsets", async function (assert) {
    const theme = createTheme(this.owner, [
      { target: "common", name: "scss", value: "a {\n  color: $primary;\n}" },
    ]);

    await render(
      <template>
        <AdminThemeEditor
          @currentTargetName="common"
          @fieldName="scss"
          @theme={{theme}}
        />
      </template>
    );
    await waitFor(".cm-lint-marker-warning");

    await fillInCodeEditor(".code-editor", "b {\n  color: $success;\n}");

    assert.dom(".field-warning").exists("the summary remains visible");
    assert
      .dom(".cm-lint-marker-warning")
      .exists({ count: 1 }, "the gutter still marks the line");
    assert
      .dom(".cm-lintRange-warning")
      .includesText("$success", "the replacement is underlined");
  });

  test("shows the saved field after switching back to it", async function (assert) {
    const theme = createTheme(this.owner, [
      { target: "common", name: "scss", value: "a {}" },
      { target: "common", name: "header", value: "<b></b>" },
    ]);
    const state = trackedObject({ fieldName: "scss" });

    await render(
      <template>
        <AdminThemeEditor
          @currentTargetName="common"
          @fieldName={{state.fieldName}}
          @theme={{theme}}
        />
      </template>
    );
    await waitFor(".code-editor .codemirror-editor");
    await fillInCodeEditor(".code-editor", "a { color: red; }");

    // A save response carries what the server stored.
    theme.set("theme_fields", [
      { target: "common", name: "scss", value: "a { color: blue; }" },
      { target: "common", name: "header", value: "<b></b>" },
    ]);
    await settled();
    assert.strictEqual(
      codeEditorValue(".code-editor"),
      "a { color: red; }",
      "keeps the current typing"
    );

    state.fieldName = "header";
    await settled();
    state.fieldName = "scss";
    await settled();

    assert.strictEqual(codeEditorValue(".code-editor"), "a { color: blue; }");
  });

  test("maps the JS starter code to an empty field", async function (assert) {
    const theme = createTheme(this.owner, [
      { target: "common", name: "scss", value: "a {}" },
    ]);
    const state = trackedObject({ fieldName: "js" });

    await render(
      <template>
        <AdminThemeEditor
          @currentTargetName="common"
          @fieldName={{state.fieldName}}
          @theme={{theme}}
        />
      </template>
    );
    await waitFor(".code-editor .codemirror-editor");
    const starter = codeEditorValue(".code-editor");
    assert.true(starter.includes("apiInitializer"), "offers the starter code");

    await fillInCodeEditor(".code-editor", "");
    assert.strictEqual(codeEditorValue(".code-editor"), "", "stays empty");

    state.fieldName = "scss";
    await settled();
    state.fieldName = "js";
    await settled();
    assert.strictEqual(
      codeEditorValue(".code-editor"),
      starter,
      "offers the starter code again when reopened"
    );

    await fillInCodeEditor(".code-editor", "x");
    await fillInCodeEditor(".code-editor", starter);
    assert.strictEqual(
      codeEditorValue(".code-editor"),
      starter,
      "keeps showing the starter code when edited back to it"
    );
    assert.strictEqual(
      theme.getField("common", "js"),
      "",
      "stores it as empty"
    );
  });
});
