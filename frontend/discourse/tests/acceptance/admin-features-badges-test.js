import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import badgeFixtures from "discourse/tests/fixtures/badges-fixture";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function badges(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/badges.json", () => {
      const json = cloneJSON(badgeFixtures["/admin/badges.json"]);
      json.admin_badges.triggers = { none: 0 };
      json.badge_types = [{ id: 3, name: "Bronze" }];
      json.badge_groupings = [{ id: 1, name: "Alpha", position: 10 }];
      return helper.response(json);
    });
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          { setting: "enable_badges", value: true, type: "bool" },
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
  });
}

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance("Admin - Badges feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  badges(needs);

  test("a badge's pages stay at today's URLs", async function (assert) {
    await visit("/admin/badges");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click('.admin-badge-list-item span[data-badge-name="Only image"]');

    assert.strictEqual(currentURL(), "/admin/badges/2");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".award-badge");

    assert.strictEqual(currentURL(), "/admin/badges/award/new");

    await click('.admin-badge-list-item span[data-badge-name="Only icon"]');

    assert.strictEqual(currentURL(), "/admin/badges/award/1");

    await click(".current-badge .btn-normal");

    assert.strictEqual(currentURL(), "/admin/badges");
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/members/badges/badges/2");

    assert.dom(".page-not-found").exists();
    assert.dom(".current-badge").doesNotExist();
  });
});

acceptance(
  "Admin - Badges feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    badges(needs);

    test("the Badges tab lists the badges", async function (assert) {
      await visit("/admin/features/members/badges/badges");

      assert.true(
        document.title.startsWith("Badges - Admin - "),
        document.title
      );

      assert.dom(".admin-feature-tab .admin-badge-list-item").exists();
      assert
        .dom(".admin-feature-tab .current-badge h2")
        .hasText(i18n("admin.badges.badge_intro.title"));
      assert
        .dom(".admin-feature-tab__page-embed")
        .hasClass("admin-badges", "the list keeps its styles' scope");
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("a badge opens under the tab", async function (assert) {
      await visit("/admin/features/members/badges/badges");
      await click('.admin-badge-list-item span[data-badge-name="Only image"]');

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/2"
      );
      assert
        .dom(".admin-contents")
        .hasClass("admin-badges", "the page keeps its styles' scope");
      assert.dom(".current-badge").exists();
      assert.deepEqual(
        crumbs(),
        ["Admin", "Members", "Badges", "Badges"],
        "the feature's trail leads to the tab"
      );

      await click('.admin-badge-list-item span[data-badge-name="Only icon"]');

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/1",
        "the list beside it opens the other badge under the tab"
      );
    });

    test("a new badge opens under the tab", async function (assert) {
      await visit("/admin/features/members/badges/badges");
      await click(".new-badge");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/new"
      );
      assert.dom(".current-badge").exists();
    });

    test("awarding opens under the tab and cancel returns to it", async function (assert) {
      await visit("/admin/features/members/badges/badges");
      await click(".award-badge");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/new/award"
      );

      await click('.admin-badge-list-item span[data-badge-name="Only icon"]');

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/1/award"
      );

      await click(".current-badge .btn-normal");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges",
        "cancel is the tab"
      );
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/badges/2");

      assert.strictEqual(
        currentURL(),
        "/admin/features/members/badges/badges/2"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".current-badge").exists();
    });
  }
);
