import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const PERMALINK = {
  id: 38,
  url: "c/feature/announcements",
  permalink_type: "category",
  permalink_type_value: "67",
  category_id: 67,
  category_name: "announcements",
  category_url: "/c/announcements/67",
};

function permalinks(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/permalinks.json", () => helper.response([PERMALINK]));
    server.get("/admin/permalinks/38", () =>
      helper.response({ permalink: PERMALINK })
    );
    server.put("/admin/permalinks/38", () =>
      helper.response({ permalink: PERMALINK })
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
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance("Admin - Permalinks feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  permalinks(needs);

  test("a permalink's pages stay at today's URLs", async function (assert) {
    await visit("/admin/config/permalinks");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".admin-permalink-item__edit");

    assert.strictEqual(currentURL(), "/admin/config/permalinks/38");
    assert.dom(".admin-permalink-form").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/config/permalinks");

    await click(".admin-permalinks__header-add-permalink");

    assert.strictEqual(currentURL(), "/admin/config/permalinks/new");
  });

  test("saving a permalink returns to today's list", async function (assert) {
    await visit("/admin/config/permalinks/38");
    await click(".admin-permalink-form .btn-primary");

    assert.strictEqual(currentURL(), "/admin/config/permalinks");
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/site/tracking-and-seo/permalinks/38");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-permalink-form").doesNotExist();
  });
});

acceptance(
  "Admin - Permalinks feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    permalinks(needs);

    test("the Permalinks tab lists the permalinks", async function (assert) {
      await visit("/admin/features/site/tracking-and-seo/permalinks");

      assert
        .dom(".admin-feature-tab .admin-permalink-item__edit")
        .exists({ count: 1 });
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("editing a permalink opens its page under the tab", async function (assert) {
      await visit("/admin/features/site/tracking-and-seo/permalinks");
      await click(".admin-permalink-item__edit");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/tracking-and-seo/permalinks/38"
      );
      assert.dom(".admin-permalink-form").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Site", "Tracking & SEO", "Permalinks"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/tracking-and-seo/permalinks",
        "back is the tab"
      );
    });

    test("saving a permalink returns to the tab", async function (assert) {
      await visit("/admin/features/site/tracking-and-seo/permalinks/38");
      await click(".admin-permalink-form .btn-primary");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/tracking-and-seo/permalinks"
      );
      assert.dom(".admin-permalink-item__edit").exists({ count: 1 });
    });

    test("a new permalink opens under the tab", async function (assert) {
      await visit("/admin/features/site/tracking-and-seo/permalinks");
      await click(".admin-permalinks__header-add-permalink");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/tracking-and-seo/permalinks/new"
      );
      assert.dom(".admin-permalink-form").exists();
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/config/permalinks/38");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/tracking-and-seo/permalinks/38"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".admin-permalink-form").exists();
    });
  }
);
