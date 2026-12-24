import { click, currentURL, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const MENU = ".admin-feature-tab .d-filter-controls__dropdown";
const TEMPLATE_ID = "user_notifications.admin_login";

const SETTINGS = {
  available_locales: [{ name: "English", value: "en" }],
  default_locale: "en",
};

function emailTemplates(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/email/templates", () =>
      helper.response({
        email_templates: [
          {
            id: TEMPLATE_ID,
            title: "Admin login",
            subject: "Subject",
            body: "Body",
            interpolation_keys: [],
            can_revert: false,
          },
        ],
      })
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance(
  "Admin - Email templates feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    needs.settings(SETTINGS);
    emailTemplates(needs);

    test("a template's page stays at today's URL", async function (assert) {
      await visit("/admin/email/templates");

      assert.dom(".admin-feature-tab").doesNotExist();

      await click(".admin-email-templates__name");

      assert.strictEqual(currentURL(), `/admin/email/templates/${TEMPLATE_ID}`);
      assert.dom(".email-template__subject").exists();
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });

    test("the page under the feature tab is not found", async function (assert) {
      await visit(
        `/admin/features/site/email-settings/templates/${TEMPLATE_ID}`
      );

      assert.dom(".page-not-found").exists();
      assert.dom(".email-template__subject").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Email templates feature, detail page under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ ...SETTINGS, admin_new_navigation: true });
    emailTemplates(needs);

    test("the Templates tab lists the templates", async function (assert) {
      await visit("/admin/features/site/email-settings/templates");

      assert.dom(".admin-feature-tab .admin-email-templates__name").exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    // parity: email.templates.filter-overridden
    test("the overridden filter is a menu that the URL can set", async function (assert) {
      await visit(
        "/admin/features/site/email-settings/templates?overridden=true"
      );
      assert.dom(MENU).hasValue("true");
      assert.dom(".admin-email-templates__name").doesNotExist();

      await click(".admin-feature-tab .d-filter-controls__reset");
      assert.dom(MENU).hasValue("all");
      assert.dom(".admin-email-templates__name").exists();

      await select(MENU, "true");
      assert.dom(".admin-email-templates__name").doesNotExist();
    });

    test("a template opens under the tab", async function (assert) {
      await visit("/admin/features/site/email-settings/templates");
      await click(".admin-email-templates__name");

      assert.strictEqual(
        currentURL(),
        `/admin/features/site/email-settings/templates/${TEMPLATE_ID}`
      );
      assert.dom(".email-template__subject").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Site", "Email settings", "Templates"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/email-settings/templates",
        "back is the tab"
      );
    });

    test("today's URL opens the page under the tab", async function (assert) {
      await visit(`/admin/email/templates/${TEMPLATE_ID}`);

      assert.strictEqual(
        currentURL(),
        `/admin/features/site/email-settings/templates/${TEMPLATE_ID}`
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".email-template__subject").exists();
    });
  }
);
