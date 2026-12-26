import {
  blur,
  click,
  currentURL,
  fillIn,
  find,
  focus,
  select,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("Admin - Email Templates - URL filters", function (needs) {
  needs.user();
  needs.settings({
    available_locales: [{ name: "English", value: "en" }],
    default_locale: "en",
  });

  needs.pretender((server, helper) => {
    server.get("/admin/email/templates/user_notifications.admin_login", () =>
      helper.response({
        email_template: {
          id: "user_notifications.admin_login",
          title: "Admin login",
          subject: "Subject",
          body: "Body",
          interpolation_keys: ["site_name"],
          can_revert: true,
        },
      })
    );
    server.delete("/admin/email/templates/user_notifications.admin_login", () =>
      helper.response({
        email_template: { subject: "Default subject", body: "Default body" },
      })
    );
    server.get("/admin/email/templates", () =>
      helper.response({
        email_templates: [
          {
            id: "user_notifications.admin_login",
            title: "Admin Login",
            subject: "Subject",
            body: "Body",
            interpolation_keys: ["site_name"],
            can_revert: true,
          },
          {
            id: "user_notifications.signup",
            title: "Signup",
            can_revert: true,
          },
          {
            id: "user_notifications.account_created",
            title: "Account Created",
            can_revert: false,
          },
        ],
      })
    );
  });

  // parity: email.templates.revert.confirm
  test("reverts to the default after a confirmation", async function (assert) {
    await visit("/admin/email/templates/user_notifications.admin_login");
    await click(".email-template .save-button .btn:last-child");
    assert
      .dom(".dialog-header")
      .includesText(i18n("admin.customize.email_templates.revert_confirm"));

    await click(".dialog-footer .btn-primary");
    assert.dom(".email-template__subject").hasValue("Default subject");
  });

  // parity: email.templates.insert-key
  test("a key is inserted where the cursor was", async function (assert) {
    await visit("/admin/email/templates/user_notifications.admin_login");
    const subject = find(".email-template__subject");
    await focus(subject);
    subject.setSelectionRange(0, 0);
    await blur(subject);
    await click("button.interpolation-keys__pill");

    assert.dom(subject).hasValue("%{site_name}Subject");
    assert.dom("button.interpolation-keys__pill").hasClass("is-used");
  });

  // parity: email.templates.preview
  test("opens the saved template preview in a new tab", async function (assert) {
    await visit("/admin/email/templates/user_notifications.admin_login");
    assert
      .dom(".email-template__preview")
      .hasAttribute(
        "href",
        "/admin/email/preview?email_type=template%3Auser_notifications.admin_login",
        "opens the saved template in the preview tool"
      )
      .hasAttribute("target", "_blank", "keeps the template editor open");
  });

  // parity: email.templates.edit.back
  test("the template editor links back to the templates tab", async function (assert) {
    await visit("/admin/email/templates/user_notifications.admin_login");
    await click(".back-to-email-templates .back-button");

    assert.strictEqual(
      currentURL(),
      "/admin/features/email-settings/templates"
    );
  });

  test("seeds and updates the URL filters", async function (assert) {
    await visit("/admin/email/templates?filter=login&overridden=true");

    assert.dom(".d-filter-controls__input").hasValue("login");
    assert.dom(".d-filter-controls__dropdown").hasValue("true");
    assert.dom("tr.email-templates-list__row").exists({ count: 1 });

    await fillIn(".d-filter-controls__input", "sign");
    assert.strictEqual(
      currentURL(),
      "/admin/features/email-settings/templates?filter=sign&overridden=true"
    );

    await select(".d-filter-controls__dropdown", "all");
    assert.strictEqual(
      currentURL(),
      "/admin/features/email-settings/templates?filter=sign"
    );
    assert.dom("tr.email-templates-list__row").exists({ count: 1 });

    await select(".d-filter-controls__dropdown", "true");
    await click(".d-filter-controls__reset");
    assert.strictEqual(
      currentURL(),
      "/admin/features/email-settings/templates"
    );
    assert.dom("tr.email-templates-list__row").exists({ count: 3 });
  });

  test("does not retain overridden state across visits", async function (assert) {
    await visit("/admin/email/templates?overridden=true");
    assert.dom(".d-filter-controls__dropdown").hasValue("true");

    await visit("/admin/customize/site_texts");
    await visit("/admin/email/templates");

    assert.dom(".d-filter-controls__dropdown").hasValue("all");
    assert.dom("tr.email-templates-list__row").exists({ count: 3 });
  });
});
