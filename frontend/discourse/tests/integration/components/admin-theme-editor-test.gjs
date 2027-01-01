import { trackedObject } from "@ember/reactive/collections";
import { click, render, settled, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminThemeEditor from "discourse/admin/components/admin-theme-editor";
import {
  codeEditorValue,
  fillInCodeEditor,
} from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { i18n } from "discourse-i18n";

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

  // parity: themes.editor.maximize
  test("maximizes and restores the editor", async function (assert) {
    const theme = createTheme(this.owner, []);
    const state = trackedObject({ maximized: false });
    const setMaximized = (maximized) => (state.maximized = maximized);
    const button = ".theme-editor-maximize";

    await render(
      <template>
        <AdminThemeEditor
          @currentTargetName="common"
          @fieldName="scss"
          @maximized={{state.maximized}}
          @setMaximized={{setMaximized}}
          @theme={{theme}}
        />
      </template>
    );
    await click(button);
    assert.true(state.maximized);
    assert
      .dom(button)
      .hasAttribute("title", i18n("admin.customize.theme.minimize_editor"));

    await click(button);
    assert.false(state.maximized);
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
