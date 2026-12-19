import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const WEB_HOOK = {
  id: 1,
  payload_url: "https://example.com/hook",
  content_type: 1,
  last_delivery_status: 1,
  web_hook_event_types: [],
  categories: [],
  groups: [],
  active: true,
};

const EXTRAS = {
  grouped_event_types: {},
  default_event_types: [],
  content_types: [{ id: 1, name: "application/json" }],
  delivery_statuses: [{ id: 1, name: "inactive" }],
};

function webhooks(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/api/web_hooks", () =>
      helper.response({
        web_hooks: [WEB_HOOK],
        extras: EXTRAS,
        total_rows_web_hooks: 1,
      })
    );
    server.get("/admin/api/web_hooks/1", () =>
      helper.response({ web_hook: WEB_HOOK, extras: EXTRAS })
    );
    server.get("/admin/api/web_hook_events/1", () =>
      helper.response({ web_hook_events: [], total_rows_web_hook_events: 0 })
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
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

acceptance("Admin - Webhooks feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  webhooks(needs);

  test("a webhook's pages stay at today's URLs", async function (assert) {
    await visit("/admin/api/web_hooks");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".key-url a");

    assert.strictEqual(currentURL(), "/admin/api/web_hooks/1/edit");
    assert.dom(".web-hook-container").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/api/web_hooks");

    await click(".key a");

    assert.strictEqual(currentURL(), "/admin/api/web_hooks/1");
    assert.dom(".admin-webhooks__summary").exists();
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/developers/webhooks/settings/1");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-webhooks__summary").doesNotExist();
  });
});

acceptance(
  "Admin - Webhooks feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    webhooks(needs);

    test("the Webhooks tab lists the webhooks", async function (assert) {
      await visit("/admin/features/developers/webhooks/settings");

      assert.dom(".admin-feature-tab .key-url").exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("a webhook's events open under the tab", async function (assert) {
      await visit("/admin/features/developers/webhooks/settings");
      await click(".key a");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings/1"
      );
      assert.dom(".admin-webhooks__summary").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Developer", "Webhooks"],
        "the feature's trail leads to the tab"
      );

      await click(".admin-webhooks__edit-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings/1/edit"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings",
        "back is the tab"
      );
    });

    test("editing a webhook opens under the tab", async function (assert) {
      await visit("/admin/features/developers/webhooks/settings");
      await click(".key-url a");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings/1/edit"
      );
      assert.dom(".web-hook-container").exists();
    });

    test("a new webhook opens under the tab", async function (assert) {
      await visit("/admin/features/developers/webhooks/settings");
      await click(".admin-webhooks__add");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings/new"
      );
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/api/web_hooks/1");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/webhooks/settings/1"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".admin-webhooks__summary").exists();
    });
  }
);
