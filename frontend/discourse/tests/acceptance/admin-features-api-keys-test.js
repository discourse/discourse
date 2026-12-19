import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const API_KEY = {
  id: 3,
  description: "Deploy key",
  scope_mode: "global",
  truncated_key: "abcd",
  created_at: "2026-12-01T10:00:00Z",
};

function apiKeys(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/api/keys", () =>
      helper.response({ keys: [API_KEY], total_rows_keys: 1 })
    );
    server.get("/admin/api/keys/3", () => helper.response({ key: API_KEY }));
    server.get("/admin/api/keys/scopes.json", () =>
      helper.response({ default_allowed_ips: [], scopes: {} })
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

acceptance("Admin - API keys feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  apiKeys(needs);

  test("an API key's pages stay at today's URLs", async function (assert) {
    await visit("/admin/api/keys");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".key-description");

    assert.strictEqual(currentURL(), "/admin/api/keys/3");
    assert.dom(".api-key-show").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/api/keys");
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/developers/api-keys/api-keys/3");

    assert.dom(".page-not-found").exists();
    assert.dom(".api-key-show").doesNotExist();
  });
});

acceptance(
  "Admin - API keys feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    apiKeys(needs);

    test("the API keys tab lists the keys", async function (assert) {
      await visit("/admin/features/developers/api-keys/api-keys");

      assert.dom(".admin-feature-tab .key-description").hasText("Deploy key");
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("a key opens under the tab", async function (assert) {
      await visit("/admin/features/developers/api-keys/api-keys");
      await click(".key-description");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys/3"
      );
      assert.dom(".api-key-show").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Developer", "API keys", "API keys"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys",
        "back is the tab"
      );
    });

    test("a new key opens under the tab and cancel returns to it", async function (assert) {
      await visit("/admin/features/developers/api-keys/api-keys");
      await click(".admin-api-keys__add");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys/new"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys",
        "back is the tab"
      );
    });

    test("the tab keeps the list's filter in its URL", async function (assert) {
      await visit("/admin/features/developers/api-keys/api-keys?username=sam");

      assert.dom(".admin-api_keys__filter").includesText("sam");

      await click(".admin-api_keys__show-all");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys"
      );
      assert.dom(".admin-api_keys__filter").doesNotExist();
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/api/keys/3");

      assert.strictEqual(
        currentURL(),
        "/admin/features/developers/api-keys/api-keys/3"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".api-key-show").exists();
    });
  }
);
