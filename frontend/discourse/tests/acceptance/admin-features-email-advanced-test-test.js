import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/email-settings/advanced-test";

function advancedTest(needs) {
  needs.pretender((server, helper) => {
    server.post("/admin/email/advanced-test", () =>
      helper.response({ format: 1, text: "Hello", elided: "Bye" })
    );
    server.get("/admin/email/server-settings.json", () => helper.response({}));
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Email advanced test feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    advancedTest(needs);

    test("today's advanced test page stays", async function (assert) {
      await visit("/admin/email/advanced-test");

      assert.strictEqual(currentURL(), "/admin/email/advanced-test");
      assert.dom(".email-advanced-test").exists();
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Email advanced test feature, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    advancedTest(needs);

    test("the tab parses a pasted email in place, and keeps it when you come back", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();

      await fillIn(
        ".admin-feature-tab[data-tab-id='advanced-test'] textarea.email-body",
        "Hello\n\nBye"
      );
      await click(".email-advanced-test button");

      assert.dom(".text pre").hasText("Hello");
      assert.dom(".elided pre").hasText("Bye");

      await visit("/admin/email/server-settings");
      await visit(TAB);

      assert.dom("textarea.email-body").hasValue("Hello\n\nBye");
      assert.dom(".text pre").hasText("Hello");
    });

    test("today's advanced test URL opens the tab", async function (assert) {
      await visit("/admin/email/advanced-test");

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab .email-advanced-test").exists();
    });
  }
);
