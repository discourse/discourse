import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { disableClearA11yAnnouncementsInTests } from "discourse/services/a11y";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const PATH = "/session/email-login/example";

acceptance("Email login - headings and announcements", function (needs) {
  needs.hooks.beforeEach(function () {
    disableClearA11yAnnouncementsInTests();
  });

  test("a link that no longer works has a heading and announces why", async function (assert) {
    pretender.get(`${PATH}.json`, () =>
      response({
        error:
          'Oops! The link you used no longer works. You can <a href="/login">Log In</a> now.',
      })
    );

    await visit(PATH);

    assert
      .dom(".email-login h1")
      .hasText(i18n("login.title"), "the page has a main heading");
    assert.strictEqual(
      this.owner.lookup("service:a11y").assertiveMessage,
      "Oops! The link you used no longer works. You can Log In now.",
      "the error is announced as text, without its markup"
    );
  });

  test("a working link has a main heading and announces nothing", async function (assert) {
    pretender.get(`${PATH}.json`, () =>
      response({ can_login: true, token: "example", token_email: "a@b.com" })
    );

    await visit(PATH);

    assert
      .dom(".email-login h1")
      .includesText(
        i18n("email_login.confirm_title", { site_name: "" }).trim(),
        "the confirmation title is the main heading"
      );
    assert.strictEqual(
      this.owner.lookup("service:a11y").assertiveMessage,
      undefined,
      "nothing is announced when the link works"
    );
  });
});
