import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import {
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
} from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Home and Favorites", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender((server, helper) => {
    stubAdminFeatureRequests(server, helper);
    server.post("/admin/features/favorites.json", (request) => {
      const page = Object.fromEntries(new URLSearchParams(request.requestBody));
      return helper.response({ pages: [page] });
    });
    server.delete("/admin/features/favorites.json", () =>
      helper.response({ pages: [] })
    );
  });

  test("starring a feature adds it to Favorites in the sidebar", async function (assert) {
    await visit(adminFeatureUrl("branding", "fonts"));
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Branding › Fonts");
  });

  test("a starred feature reads as starred on the tab it opens on", async function (assert) {
    const branding = adminFeatureUrl("branding");
    pretender.get("/admin/features/favorites.json", () =>
      response({ pages: [{ url: branding, title: "Branding" }] })
    );
    pretender.delete("/admin/features/favorites.json", (request) => {
      assert.step(new URLSearchParams(request.requestBody).get("url"));
      return response({ pages: [] });
    });

    await visit(branding);
    assert.strictEqual(currentURL(), adminFeatureUrl("branding", "logo"));
    assert.dom(".admin-feature-favorite").hasClass("--active");

    await visit(adminFeatureUrl("branding", "fonts"));
    assert.dom(".admin-feature-favorite").doesNotHaveClass("--active");

    await visit(adminFeatureUrl("branding", "logo"));
    await click(".admin-feature-favorite");
    assert.verifySteps([branding], "unstars the feature");
  });

  test("a group's page of cards can be starred too", async function (assert) {
    await visit(adminFeatureUrl("appearance"));
    await click(".admin-feature-favorite");

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("Appearance");
  });

  test("any admin page can be added to Favorites and removed again", async function (assert) {
    await visit("/admin/all-settings");
    assert
      .dom(".admin-favorites-empty-state")
      .exists("says how to add a favorite");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-header-button"
    );

    assert
      .dom(".sidebar-section[data-section-name='admin-favorites']")
      .includesText("All settings");

    await click(
      ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-hover-button"
    );
    assert
      .dom(
        ".sidebar-section[data-section-name='admin-favorites'] .sidebar-section-link"
      )
      .doesNotExist();
  });

  test("Home greets the admin", async function (assert) {
    await visit("/admin");

    const user = this.owner.lookup("service:current-user");
    assert
      .dom(".admin-home__greeting")
      .includesText(user.name || user.username);
  });

  test("admin search is the command center, not the sidebar", async function (assert) {
    await visit("/admin");
    assert.dom(".sidebar-search").doesNotExist();

    await click(".admin-home__search");
    assert.dom(".command-center-modal").exists("on with the change");

    await fillIn(".command-center__input", "logo");
    await click("[data-command-id='admin-all-settings:logo']");

    assert.strictEqual(currentURL(), "/admin/all-settings?filter=logo");
    assert.dom(".admin-site-settings-filter-controls__input").hasValue("logo");
  });
});

acceptance("Admin - Home with unseen features", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  needs.settings({ navigation_menu: "sidebar" });

  // parity: sidebar.whats-new.dot
  test("Home shows a dot while there are unseen features", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
      )
      .exists();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_dashboard'] .admin-sidebar-nav-link__dot"
      )
      .doesNotExist();
  });
});

acceptance(
  "Admin - Home with unseen features for moderators",
  function (needs) {
    needs.user({ admin: false, moderator: true, has_unseen_features: true });
    needs.settings({ navigation_menu: "sidebar" });

    // parity: sidebar.whats-new.dot
    test("Home shows a dot while there are unseen features", async function (assert) {
      await visit("/admin");

      assert
        .dom(
          ".sidebar-section-link[data-link-name='admin_ia_home'] .admin-sidebar-nav-link__dot"
        )
        .exists();
    });
  }
);
