import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import { tabSettings } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

const setting = (name, value = "", def = "") => ({
  setting: name,
  description: `${name} description`,
  value,
  default: def,
  type: "string",
  category: "required",
});

async function transitionTo(...args) {
  const router = getOwnerWithFallback().lookup("service:router");
  try {
    await router.transitionTo(...args);
  } catch {
    // A redirected transition is aborted.
  }
}

function settingsData(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: tabSettings(),
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [setting("logo")] })
    );
    server.get("/admin/site_settings.json", () =>
      helper.response({
        site_settings: [
          setting("logo"),
          setting("digest_logo"),
          setting("allow_uppercase_posts", "true", "false"),
        ],
      })
    );
  });
}

acceptance("Admin - All settings, new navigation off", function (needs) {
  const permalinkPaths = [];

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (permalinkPaths.length = 0));
  needs.pretender((server, helper) => {
    server.get("/permalink-check.json", (request) => {
      permalinkPaths.push(request.queryParams.path);
      return helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      });
    });
  });

  test("its URL is handled like any unknown admin URL", async function (assert) {
    await visit("/admin/all-settings?filter=logo");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-contents").doesNotExist();
    assert.dom(".admin-all-settings").doesNotExist();
    assert.strictEqual(currentURL(), "/admin/all-settings?filter=logo");
    assert.deepEqual(permalinkPaths, ["/admin/all-settings?filter=logo"]);
  });
});

acceptance("Admin - All settings, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  settingsData(needs);

  test("lists every setting by its feature and keeps the filter in the URL", async function (assert) {
    await visit("/admin/all-settings");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "All settings"]);
    assert.dom(".admin-all-settings__group").exists({ count: 2 });

    await click("[data-group='branding'] .admin-all-settings__group-toggle");
    assert.dom("[data-group='branding'] [data-setting='logo']").exists();

    await fillIn(".d-filter-controls__input", "uppercase");

    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert
      .dom("[data-group='legacy'] [data-setting='allow_uppercase_posts']")
      .exists();
    assert.strictEqual(currentURL(), "/admin/all-settings?filter=uppercase");

    await click(".d-filter-controls__reset");
    assert.strictEqual(currentURL(), "/admin/all-settings");
  });

  test("Branding gets an Advanced tab for the setting its Logo tab leaves out", async function (assert) {
    await visit("/admin/features/appearance/branding/logo");

    assert.dom(".admin-feature-item__tab[data-tab-id='advanced']").exists();
    assert.dom(".admin-feature-tab .admin-settings-form__card").exists();
    assert
      .dom(".admin-feature-tab .admin-config-area-card__toggle-button")
      .doesNotExist("a tab's groups are static");
    assert.dom(".admin-feature-tab .collapsable").doesNotExist();

    await click(".admin-feature-item__tab[data-tab-id='advanced'] a");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/advanced"
    );
    assert.dom(".admin-feature-tab[data-tab-id='advanced']").exists();
  });

  test("a tab's All settings URL opens it filtered to that tab, under its feature", async function (assert) {
    await visit("/admin/all-settings?tab=branding%2Flogo");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Appearance",
      "Branding",
      "All settings",
    ]);
    assert.dom(".admin-all-settings__group").exists({ count: 1 });
    assert
      .dom(".admin-all-settings__back")
      .hasAttribute("href", "/admin/features/appearance/branding/logo");

    await click(".admin-all-settings__tab a");

    assert.strictEqual(currentURL(), "/admin/all-settings");
    assert.dom(".admin-all-settings__group").exists({ count: 2 });
  });
});

acceptance(
  "Admin - All settings, old URLs, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    settingsData(needs);

    test("the site settings pages open All settings, keeping their filter", async function (assert) {
      await visit("/admin/site_settings/category/required");

      assert.strictEqual(
        currentURL(),
        "/admin/all-settings?filter=category%3Arequired"
      );
      assert.dom(".admin-all-settings").exists();

      await transitionTo("adminSiteSettingsCategory", "all_results", {
        queryParams: { filter: "logo" },
      });

      assert.strictEqual(currentURL(), "/admin/all-settings?filter=logo");
    });
  }
);

acceptance(
  "Admin - All settings, old URLs, new navigation off",
  function (needs) {
    needs.user({ admin: true });

    test("the site settings pages stay", async function (assert) {
      await visit("/admin/site_settings/category/required");

      assert.strictEqual(
        currentURL(),
        "/admin/site_settings/category/required"
      );
    });
  }
);

acceptance(
  "Admin - All settings, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    settingsData(needs);

    test("sends moderators to the dashboard", async function (assert) {
      await visit("/admin/all-settings");

      assert.strictEqual(currentURL(), "/admin");
      assert.dom(".admin-all-settings").doesNotExist();
    });
  }
);
