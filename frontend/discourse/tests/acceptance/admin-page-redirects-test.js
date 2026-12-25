import { currentURL, settled, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function featureData(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
    server.get("/admin/customize/site_texts/:id", (request) =>
      helper.response({ site_text: { id: request.params.id, value: "" } })
    );
  });
}

async function transitionTo(...args) {
  const router = getOwnerWithFallback().lookup("service:router");
  try {
    await router.transitionTo(...args);
  } catch {
    // A redirected transition is aborted.
  }
  await settled();
}

acceptance("Admin - old page URLs, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  featureData(needs);

  test("an old URL whose page is a feature tab listing its settings opens the tab", async function (assert) {
    await visit("/admin/config/logo");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo"
    );
  });

  test("an old list URL whose feature tab shows the list opens the tab", async function (assert) {
    await visit("/admin/badges");

    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges");
    assert.dom(".admin-feature-tab").exists();

    await visit("/admin/config/logo");
    await transitionTo("adminBadges.index");

    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges");
  });

  test("an old detail URL opens its page under the tab", async function (assert) {
    await visit("/admin/badges/2");

    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges/2");

    await visit("/admin/config/logo");
    await transitionTo("adminBadges.show", 2);

    assert.strictEqual(currentURL(), "/admin/features/members/badges/badges/2");
  });

  test("an in-app transition to an old page follows the map", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");
    await transitionTo("adminConfig.fonts");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/fonts"
    );

    await transitionTo("/admin/config/interface");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/interface-and-layout/settings"
    );
  });

  test("an old URL whose target opens today's page stays", async function (assert) {
    await visit("/admin/search");

    assert.strictEqual(currentURL(), "/admin/search");
  });

  test("an old URL the map sends to a tab that reads its query opens it with the query", async function (assert) {
    await visit("/admin/users/list/new");

    assert.strictEqual(
      currentURL(),
      "/admin/features/members/users/all-users?list=new"
    );
  });
});

acceptance(
  "Admin - old page URLs, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    featureData(needs);

    test("an old URL opens the feature tab they have", async function (assert) {
      await visit("/admin/customize/watched_words/action/block");

      assert.strictEqual(
        currentURL(),
        "/admin/features/moderation/watched-words/block"
      );
    });

    test("an old URL whose tab is for admins stays", async function (assert) {
      await visit("/admin/config/logo");

      assert.strictEqual(currentURL(), "/admin/config/logo");
    });
  }
);

acceptance("Admin - old page URLs, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: false });
  featureData(needs);

  test("old URLs open today's pages", async function (assert) {
    await visit("/admin/config/logo");

    assert.strictEqual(currentURL(), "/admin/config/logo");

    await transitionTo("adminConfig.fonts");

    assert.strictEqual(currentURL(), "/admin/config/fonts");

    await visit("/admin/badges");

    assert.strictEqual(currentURL(), "/admin/badges");
    assert.dom(".admin-feature-tab").doesNotExist();

    await visit("/admin/badges/2");

    assert.strictEqual(currentURL(), "/admin/badges/2");
  });
});
