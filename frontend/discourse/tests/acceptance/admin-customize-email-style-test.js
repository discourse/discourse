import { click, currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Customize email style", function (needs) {
  needs.user({ admin: true });
  needs.pretender((server, helper) => {
    server.get("/admin/customize/email_style", () =>
      helper.response({
        email_style: {
          id: "email-style",
          html: "<div>%{email_content}</div>",
          css: "body { color: red; }",
          default_html: "<div>%{email_content}</div>",
          default_css: "body { color: red; }",
        },
      })
    );
  });

  // parity: email.appearance.tabs
  test("opens on HTML and switches to CSS", async function (assert) {
    await visit("/admin/customize/email_style");
    assert.strictEqual(currentURL(), "/admin/customize/email_style/html");

    await click("a[href='/admin/customize/email_style/css']");
    assert.strictEqual(currentURL(), "/admin/customize/email_style/css");
  });

  // parity: email.appearance.save
  test("saving sends the edited CSS", async function (assert) {
    pretender.put("/admin/customize/email_style", (request) => {
      assert.step(request.requestBody.includes("green") ? "saved" : "wrong");
      return response({ email_style: {} });
    });

    await visit("/admin/customize/email_style/css");
    assert.dom(".admin-footer .btn-primary").isDisabled();

    await fillInCodeEditor(".code-editor", "body { color: green; }");
    await click(".admin-footer .btn-primary");

    assert.verifySteps(["saved"]);
  });

  // parity: email.appearance.unsaved-changes
  test("leaving with unsaved changes asks to discard them", async function (assert) {
    await visit("/admin/customize/email_style/css");
    await fillInCodeEditor(".code-editor", "body { color: green; }");
    await this.owner
      .lookup("service:router")
      .transitionTo("admin")
      .catch(() => {});
    await settled();

    assert.dom(".dialog-body").exists();
    assert.strictEqual(currentURL(), "/admin/customize/email_style/css");
  });
});
