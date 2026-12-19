import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const SETTINGS = {
  available_locales: [{ name: "English", value: "en" }],
  default_locale: "en",
};

function featureData(needs) {
  needs.pretender((server, helper) => {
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

acceptance("Admin - Site texts feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings(SETTINGS);
  featureData(needs);

  test("a site text's page stays at today's URL", async function (assert) {
    await visit("/admin/customize/site_texts?q=Test");

    assert.dom(".admin-feature-tab").doesNotExist();
    assert.dom(".d-page-header").exists("today's header");

    await click('[data-site-text-id="site.test"] .site-text-edit');

    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts/site.test?locale=en"
    );
    assert.dom(".edit-site-text__key").hasText("site.test");
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".go-back");

    assert.strictEqual(
      currentURL(),
      "/admin/customize/site_texts?locale=en&q=Test",
      "back is today's search"
    );
  });

  test("the page under the feature tab is not found", async function (assert) {
    await visit("/admin/features/site/localization/site-texts/site.test");

    assert.dom(".page-not-found").exists();
    assert.dom(".edit-site-text__key").doesNotExist();
  });
});

acceptance(
  "Admin - Site texts feature, detail page under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ ...SETTINGS, admin_new_navigation: true });
    featureData(needs);

    test("the Site texts tab searches with the tab's query params", async function (assert) {
      await visit("/admin/features/site/localization/site-texts");

      assert.dom(".admin-feature-tab .site-text-search").exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();

      await fillIn(".site-text-search", "Test");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/localization/site-texts?q=Test"
      );
      assert.dom(".site-text").exists();
    });

    test("a site text opens under the tab, and back is the tab", async function (assert) {
      await visit("/admin/features/site/localization/site-texts?q=Test");
      await click('[data-site-text-id="site.test"] .site-text-edit');

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/localization/site-texts/site.test?locale=en"
      );
      assert.dom(".edit-site-text__key").hasText("site.test");
      assert.deepEqual(
        crumbs(),
        ["Admin", "Site", "Localization", "Site texts"],
        "the feature's trail leads to the tab"
      );
      assert
        .dom(".d-breadcrumbs")
        .exists({ count: 1 }, "a single breadcrumb trail");

      await click(".go-back");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/localization/site-texts?q=Test",
        "back is the tab, search included"
      );
    });

    test("today's URLs open the tab and the page under it", async function (assert) {
      await visit("/admin/customize/site_texts?q=Test");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/localization/site-texts?q=Test"
      );

      await visit("/admin/customize/site_texts/site.test?locale=en");

      assert.strictEqual(
        currentURL(),
        "/admin/features/site/localization/site-texts/site.test?locale=en"
      );
      assert.dom(".edit-site-text__key").hasText("site.test");
      assert.dom(".d-breadcrumbs").exists({ count: 1 });
    });
  }
);
