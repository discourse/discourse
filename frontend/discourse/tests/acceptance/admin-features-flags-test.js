import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function flags(needs) {
  needs.site({ valid_flag_applies_to_types: ["Post", "Topic"] });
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
  });
}

acceptance("Admin - Flags feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  flags(needs);

  test("a flag's pages stay at today's URLs", async function (assert) {
    await visit("/admin/config/flags");

    assert.dom(".admin-feature-tab").doesNotExist();

    await click(".admin-flags__header-add-flag");

    assert.strictEqual(currentURL(), "/admin/config/flags/new");
    assert.dom(".admin-flag-form").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();

    await click(".back-button");

    assert.strictEqual(currentURL(), "/admin/config/flags");
  });

  test("the pages under the feature tab are not found", async function (assert) {
    await visit("/admin/features/moderation/moderation/flags/new");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-flag-form").doesNotExist();
  });
});

acceptance(
  "Admin - Flags feature, detail pages under the tab",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    flags(needs);

    test("the Flags tab lists the flags", async function (assert) {
      await visit("/admin/features/moderation/moderation/flags");

      assert.dom(".admin-feature-tab .admin-flag-item__name").exists();
      assert.dom(".admin-feature-tab__page").doesNotExist();
    });

    test("a new flag opens under the tab", async function (assert) {
      await visit("/admin/features/moderation/moderation/flags");
      await click(".admin-flags__header-add-flag");

      assert.strictEqual(
        currentURL(),
        "/admin/features/moderation/moderation/flags/new"
      );
      assert.dom(".admin-flag-form").exists();
      assert.deepEqual(
        [
          ...document.querySelectorAll(
            ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
          ),
        ].map((item) => item.textContent.trim()),
        ["Admin", "Community", "Moderation", "Flags & penalties", "Flags"],
        "the feature's trail leads to the tab"
      );

      await click(".back-button");

      assert.strictEqual(
        currentURL(),
        "/admin/features/moderation/moderation/flags",
        "back is the tab"
      );
    });

    test("today's URLs open the pages under the tab", async function (assert) {
      await visit("/admin/config/flags/new");

      assert.strictEqual(
        currentURL(),
        "/admin/features/moderation/moderation/flags/new"
      );
      assert.dom(".admin-detail-page__breadcrumbs").exists();
      assert.dom(".admin-flag-form").exists();
    });
  }
);
