import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

const TAB = "/admin/features/site/email-settings/preview";

function emailPreview(needs, state) {
  needs.hooks.beforeEach(() => {
    state.previews = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/email/preview.json", (request) => {
      state.previews.push(request.queryParams);
      return helper.response({
        subject: "Greetings",
        html_content: "<span>Hello world</span>",
        text_content: "Hello world",
      });
    });
    server.get("/admin/email/preview-types.json", () =>
      helper.response({
        message_types: [
          { id: "digest", title: "Summary" },
          { id: "password_reset", title: "Password reset" },
        ],
        branding_themes: [{ id: 43, title: "Draft theme" }],
        email_templates: [],
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

function queryOf(url) {
  return Object.fromEntries(new URL(url, "http://x").searchParams);
}

acceptance(
  "Admin - Email preview feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    emailPreview(needs, {});

    test("today's email preview page stays", async function (assert) {
      await visit("/admin/email/preview?email_type=password_reset");

      assert.strictEqual(
        currentURL(),
        "/admin/email/preview?email_type=password_reset"
      );
      assert.dom(".email-preview").exists();
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Email preview feature, new navigation on",
  function (needs) {
    const state = {};

    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    emailPreview(needs, state);

    test("the Preview tab previews in place and keeps the preview in its URL", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(".admin-feature-tab[data-tab-id='preview'] .email-preview")
        .exists();
      assert.strictEqual(state.previews.at(-1).email_type, "digest");
      assert.strictEqual(state.previews.at(-1).username, "eviltrout");
      assert.dom(".email-preview__subject").includesText("Greetings");

      await selectKit(".email-preview__type-selector").expand();
      await selectKit(".email-preview__type-selector").selectRowByValue(
        "password_reset"
      );
      await click(".digest-refresh-button");

      assert.strictEqual(state.previews.at(-1).email_type, "password_reset");
      assert.true(currentURL().startsWith(`${TAB}?`));
      assert.strictEqual(queryOf(currentURL()).email_type, "password_reset");
      assert.strictEqual(queryOf(currentURL()).username, "eviltrout");
    });

    test("the tab URL's preview is read", async function (assert) {
      await visit(`${TAB}?email_type=password_reset&locale=fr&theme_id=43`);

      assert.true(currentURL().startsWith(TAB));
      assert.dom(".admin-feature-tab .email-preview").exists();
      const preview = state.previews.at(-1);
      assert.strictEqual(preview.email_type, "password_reset");
      assert.strictEqual(preview.locale, "fr");
      assert.strictEqual(preview.theme_id, "43");
      assert.dom("#last-seen").doesNotExist();
    });

    test("today's email preview URL opens the tab with its query", async function (assert) {
      await visit("/admin/email/preview?email_type=password_reset");

      assert.true(currentURL().startsWith(TAB));
      assert.strictEqual(queryOf(currentURL()).email_type, "password_reset");
      assert.strictEqual(state.previews.at(-1).email_type, "password_reset");
    });

    test("today's legacy email preview URL opens the tab with its query", async function (assert) {
      await visit("/admin/email/preview-digest?theme_id=43");

      assert.true(currentURL().startsWith(TAB));
      assert.strictEqual(state.previews.at(-1).theme_id, "43");
      assert.dom(".admin-feature-tab .email-preview").exists();
    });
  }
);
