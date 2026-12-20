import { click, currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { fillInCodeEditor } from "discourse/tests/helpers/code-editor-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/email-settings/appearance";

function emailStyle(needs, state) {
  needs.hooks.beforeEach(() => {
    state.saved = [];
  });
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
    server.put("/admin/customize/email_style", (request) => {
      state.saved.push(request.requestBody);
      return helper.response({ email_style: {} });
    });
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

async function leave(owner) {
  await owner
    .lookup("service:router")
    .transitionTo("admin")
    .catch(() => {});
  await settled();
}

acceptance(
  "Admin - Email appearance feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    emailStyle(needs, {});

    test("today's email style editor stays", async function (assert) {
      await visit("/admin/customize/email_style/css");

      assert.strictEqual(currentURL(), "/admin/customize/email_style/css");
      assert.dom(".code-editor").exists();
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Email appearance feature, new navigation on",
  function (needs) {
    const state = {};

    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    emailStyle(needs, state);

    test("the Appearance tab edits in place, HTML and CSS in its URL", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='appearance'] .admin-email-appearance__fields input[value='html']"
        )
        .isChecked();
      assert.dom(".admin-feature-tab .code-editor").exists();

      await click(".admin-email-appearance__fields input[value='css']");
      assert.strictEqual(currentURL(), `${TAB}?field=css`);

      await fillInCodeEditor(".code-editor", "body { color: green; }");
      await click(".admin-footer .btn-primary");
      assert.true(state.saved.at(-1).includes("green"), "saves the CSS");

      await click(".admin-email-appearance__fields input[value='html']");
      assert.strictEqual(currentURL(), TAB, "HTML stays out of the URL");
    });

    // parity: email.appearance.unsaved-changes
    test("leaving the tab with unsaved changes asks; switching field doesn't", async function (assert) {
      await visit(`${TAB}?field=css`);
      await fillInCodeEditor(".code-editor", "body { color: green; }");

      await click(".admin-email-appearance__fields input[value='html']");
      assert.dom(".dialog-body").doesNotExist("switching field doesn't ask");
      assert.strictEqual(currentURL(), TAB);

      await leave(this.owner);
      assert.dom(".dialog-body").exists("leaving with unsaved changes asks");
      assert.strictEqual(currentURL(), TAB);

      await click(".dialog-footer .btn-default");
      assert.strictEqual(currentURL(), TAB, "staying keeps the tab");
      assert
        .dom(".admin-footer .btn-primary")
        .isEnabled("staying keeps the edits");

      await leave(this.owner);
      await click(".dialog-footer .btn-primary");
      assert.false(currentURL().startsWith(TAB), "discarding leaves");
    });

    test("leaving the tab without changes doesn't ask", async function (assert) {
      await visit(TAB);
      await leave(this.owner);

      assert.dom(".dialog-body").doesNotExist();
      assert.false(currentURL().startsWith(TAB));
    });

    test("today's email style URL opens the tab", async function (assert) {
      await visit("/admin/customize/email_style");

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab .code-editor").exists();
    });

    test("today's CSS editor URL opens the tab on CSS", async function (assert) {
      await visit("/admin/customize/email_style/css");

      assert.strictEqual(currentURL(), `${TAB}?field=css`);
      assert
        .dom(".admin-email-appearance__fields input[value='css']")
        .isChecked();
    });
  }
);
