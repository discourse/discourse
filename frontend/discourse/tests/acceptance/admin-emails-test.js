import { click, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const EMAIL = `
From: "somebody" <somebody@example.com>
To: someone@example.com
Date: Mon, 3 Dec 2018 00:00:00 -0000
Subject: This is some subject
Content-Type: text/plain; charset="UTF-8"

Hello, this is a test!

---

This part should be elided.`;

acceptance("Admin - Emails", function (needs) {
  needs.user();
  test("shows selected and elided text", async function (assert) {
    pretender.post("/admin/email/advanced-test", () => {
      return response({
        format: 1,
        text: "Hello, this is a test!",
        elided: "---\n\nThis part should be elided.",
      });
    });

    await visit("/admin/email/advanced-test");
    await fillIn("textarea.email-body", EMAIL.trim());
    await click(".email-advanced-test button");

    assert.dom(".text pre").hasText("Hello, this is a test!");
    assert.dom(".elided pre").hasText("---\n\nThis part should be elided.");
  });

  // parity: email.advanced-test.keeps-input
  test("keeps the pasted email after leaving the tab", async function (assert) {
    await visit("/admin/email/advanced-test");
    await fillIn("textarea.email-body", EMAIL.trim());
    await visit("/admin");
    await visit("/admin/features/email-settings/advanced-test");

    assert.dom("textarea.email-body").hasValue(EMAIL.trim());
  });

  test("displays received errors when testing emails", async function (assert) {
    pretender.get("/admin/email/server-settings.json", () => {
      return response({});
    });

    pretender.post("/admin/email/test", () => {
      return response(422, { errors: ["some error"] });
    });

    await visit("/admin/email/server-settings");
    await fillIn(
      ".admin-email-server-settings__test input",
      "test@example.com"
    );
    await click(".btn-primary");

    assert.dom("#dialog-holder").includesText("some error");
    assert
      .dom("#dialog-holder .dialog-body b")
      .exists("Error message can contain html");
    await click(".dialog-overlay");
  });

  // parity: email.server-settings.send-test.result
  test("says what became of the test email", async function (assert) {
    pretender.get("/admin/email/server-settings.json", () => response({}));
    pretender.post("/admin/email/test", () =>
      response({ sent_test_email_message: "Emails are turned off" })
    );

    await visit("/admin/email/server-settings");
    await fillIn(
      ".admin-email-server-settings__test input",
      "test@example.com"
    );
    await click(".admin-email-server-settings__test .btn-primary");
    assert
      .dom(".admin-email-server-settings__result")
      .hasText("Emails are turned off");

    pretender.post("/admin/email/test", () => response(500, {}));
    await click(".admin-email-server-settings__test .btn-primary");
    assert.dom(".dialog-body").hasText(i18n("admin.email.test_error"));
  });
});
