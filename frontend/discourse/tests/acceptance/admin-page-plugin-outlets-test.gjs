import { visit } from "@ember/test-helpers";
import { test } from "qunit";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
} from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

// Outlets hosting replaces an admin page or a part of it with.
const REPLACED = [
  // parity: extension-points.outlet.admin-api-keys
  ["admin-api-keys", ["api-keys", "api-keys"], ".admin-api_keys"],
  // parity: extension-points.outlet.admin-web-hooks
  ["admin-web-hooks", ["webhooks", "webhooks"], ".admin-api_keys"],
  // parity: extension-points.outlet.admin-config-customize
  ["admin-config-customize", ["themes", "themes"], ".themes-cards-container"],
  // parity: extension-points.outlet.admin-customize-email-style-edit
  [
    "admin-customize-email-style-edit",
    ["email-settings", "appearance"],
    ".admin-footer",
  ],
  // parity: extension-points.outlet.admin-email-templates
  [
    "admin-email-templates-index",
    ["email-settings", "templates"],
    ".email-templates-list",
  ],
  // parity: extension-points.outlet.admin-customize-colors-new-button
  [
    "admin-customize-colors-new-button",
    ["color-palettes", "color-palettes"],
    ".create-new-palette",
  ],
  // parity: category-management.create-category.plugin-outlet
  [
    "admin-category-management-create",
    ["categories", "categories"],
    ".admin-feature-categories__new",
  ],
];

acceptance("Admin - Page plugin outlets", function (needs) {
  needs.user({ admin: true, can_create_category: true });
  setupTabSettings(needs.hooks);
  needs.pretender((server, helper) => {
    stubAdminFeatureRequests(server, helper);
    server.get("/admin/api/web_hooks", () =>
      helper.response({
        web_hooks: [],
        extras: {
          grouped_event_types: {},
          default_event_types: [],
          content_types: [],
          delivery_statuses: [],
        },
        total_rows_web_hooks: 0,
      })
    );
    server.get("/admin/config/customize/themes", () =>
      helper.response({ themes: [] })
    );
    server.get("/admin/customize/email_style", () =>
      helper.response({ email_style: { id: "email-style", html: "", css: "" } })
    );
    server.get("/admin/email/templates", () =>
      helper.response({ email_templates: [{ id: "signup", title: "Signup" }] })
    );
    server.get("/admin/email/templates/signup", () =>
      helper.response({ email_template: { id: "signup", title: "Signup" } })
    );
    server.get("/admin/config/colors", () =>
      helper.response({ palettes: [], extras: { default_theme: { id: 1 } } })
    );
    server.get("/admin/config/category-management/categories", () =>
      helper.response({ categories: [], has_more: false })
    );
    server.get("/admin/backups/status.json", () => helper.response({}));
    server.get("/admin/backups.json", () => helper.response([]));
  });

  function renderMarker(name) {
    withPluginApi((api) =>
      api.renderInOutlet(
        name,
        <template>
          <span class="outlet-marker">{{name}}</span>
        </template>
      )
    );
  }

  for (const [name, feature, replaced] of REPLACED) {
    test(`${name} replaces what it wraps`, async function (assert) {
      renderMarker(name);
      await visit(adminFeatureUrl(...feature));

      assert.dom(".outlet-marker").exists({ count: 1 }).hasText(name);
      assert.dom(replaced).doesNotExist();
    });
  }

  test("admin-email-templates-edit wraps one template", async function (assert) {
    renderMarker("admin-email-templates-edit");
    await visit("/admin/email/templates/signup");

    assert.dom(".outlet-marker").exists();
    assert.dom(".email-template").doesNotExist();
  });

  // parity: extension-points.outlet.before-backup-list
  test("before-backup-list sits above the backups", async function (assert) {
    renderMarker("before-backup-list");
    await visit(adminFeatureUrl("backups", "backups"));

    assert.dom(".admin-feature-tab .outlet-marker").exists();
  });
});
