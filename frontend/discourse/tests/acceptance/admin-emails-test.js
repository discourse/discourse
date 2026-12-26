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
  // parity: email.advanced-test.parse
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
  test("advanced test keeps the email and result after navigating away", async function (assert) {
    pretender.post("/admin/email/advanced-test", () =>
      response({ format: 1, text: "Hello, this is a test!", elided: "" })
    );
    pretender.get("/admin/email/server-settings.json", () => response({}));

    await visit("/admin/email/advanced-test");
    await fillIn("textarea.email-body", EMAIL.trim());
    await click(".email-advanced-test button");
    await visit("/admin/email/server-settings");
    await visit("/admin/email/advanced-test");

    assert.dom("textarea.email-body").hasValue(EMAIL.trim());
    assert.dom(".text pre").hasText("Hello, this is a test!");
  });

  // parity: email.server-settings.show
  // parity: email.server-settings.delivery-method-blank
  test("lists server settings, with the delivery method left blank", async function (assert) {
    pretender.get("/admin/email/server-settings.json", () =>
      response({
        delivery_method: "smtp",
        settings: [{ name: "address", value: "smtp.example.com" }],
      })
    );

    await visit("/admin/email/server-settings");

    assert.dom("table tr:first-child td").hasNoText();
    assert.dom("table tr:nth-child(2) th").hasText("address");
    assert.dom("table tr:nth-child(2) td").hasText("smtp.example.com");
  });

  // parity: email.server-settings.send-test.errors
  test("displays received errors when testing emails", async function (assert) {
    pretender.get("/admin/email/server-settings.json", () => {
      return response({});
    });

    pretender.post("/admin/email/test", () => {
      return response(422, { errors: ["some error"] });
    });

    await visit("/admin/email/server-settings");
    await fillIn(".admin-controls input", "test@example.com");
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
    await fillIn(".admin-controls input", "test@example.com");
    await click(".admin-controls .btn-primary");
    assert.dom(".result-message").hasText("Emails are turned off");

    pretender.post("/admin/email/test", () => response(500, {}));
    await click(".admin-controls .btn-primary");
    assert.dom(".dialog-body").hasText(i18n("admin.email.test_error"));
  });
});
