import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminEmailStyleForm from "discourse/admin/components/admin-email-style-form";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminEmailStyleForm", function (hooks) {
  setupRenderingTest(hooks);

  test("saves once the field has changed", async function (assert) {
    const styles = this.owner
      .lookup("service:store")
      .createRecord("email-style", {
        id: "email-style",
        html: "<div>%{email_content}</div>",
        css: "body { color: red; }",
      });
    pretender.put("/admin/customize/email_style", (request) => {
      assert.step(request.requestBody.includes("green") ? "saved" : "wrong");
      return response({ email_style: {} });
    });

    await render(
      <template>
        <AdminEmailStyleForm @fieldName="css" @styles={{styles}} />
      </template>
    );
    assert.dom(".admin-footer .btn-primary").isDisabled();

    await fillInCodeEditor(".code-editor", "body { color: green; }");
    await click(".admin-footer .btn-primary");

    assert.verifySteps(["saved"]);
    assert.dom(".admin-footer .btn-primary").isDisabled();
  });
});
