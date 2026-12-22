import { currentRouteName, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { OK } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Static pages", function () {
  test("/faq", async function (assert) {
    await visit("/faq");
    assert.dom(document.body).hasClass("static-faq", "/faq has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  test("/guidelines", async function (assert) {
    await visit("/guidelines");
    assert
      .dom(document.body)
      .hasClass("static-guidelines", "has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  for (const path of ["/guidelines", "/tos", "/privacy"]) {
    test(`${path} displays a category mention with its configured emoji`, async function (assert) {
      pretender.get(`${path}.html`, () =>
        OK(`<div class="cooked">
          <a class="hashtag-cooked" href="/c/site-feedback/2" data-type="category"
             data-id="2" data-slug="site-feedback" data-style-type="emoji" data-emoji="thought_balloon">
            <span class="hashtag-icon-placeholder"></span><span>Site Feedback</span>
          </a>
        </div>`)
      );

      await visit(path);

      const mention = '.body-page a[href="/c/site-feedback/2"]';
      assert.dom(mention).hasAttribute("aria-label", "Site Feedback");
      assert.dom(`${mention} img.emoji`).hasAttribute("alt", "thought_balloon");
    });
  }

  test("/conduct", async function (assert) {
    await visit("/conduct");
    assert.dom(document.body).hasClass("static-conduct", "has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  test("/tos", async function (assert) {
    await visit("/tos");
    assert.dom(document.body).hasClass("static-tos", "has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  test("/privacy", async function (assert) {
    await visit("/privacy");
    assert.dom(document.body).hasClass("static-privacy", "has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  test("/rules", async function (assert) {
    await visit("/rules");
    assert.dom(document.body).hasClass("static-rules", "has the body class");
    assert.dom(".body-page").exists("The content is present");
  });

  test("Login-required page", async function (assert) {
    this.siteSettings.login_required = true;
    await visit("/");

    assert.strictEqual(currentRouteName(), "discovery.login-required");
    assert.dom(".body-page").exists("The content is present");
    assert.dom(".sign-up-button").exists();
    assert.dom(".login-button").exists();
  });

  test("Login-required - Login Route", async function (assert) {
    this.siteSettings.login_required = true;
    await visit("/login");

    assert.strictEqual(currentRouteName(), "login");
    assert.dom(".login-fullpage").exists("The login full page form is shown");
  });
});
