import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminThemeEditor from "discourse/admin/components/admin-theme-editor";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminThemeEditor", function (hooks) {
  setupRenderingTest(hooks);

  test("warns about color variables as they are typed", async function (assert) {
    const theme = this.owner.lookup("service:store").createRecord("theme", {
      id: 1,
      name: "Theme",
      theme_fields: [{ target: "common", name: "scss", value: "a {}" }],
    });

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
});
