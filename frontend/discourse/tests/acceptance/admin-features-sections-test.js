import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { AUTO_GROUPS } from "discourse/lib/constants";
import {
  addAdminFeature,
  adminFeatureUrl,
  setupTabSettings,
  stubAdminFeatureRequests,
  translationShortcut,
} from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - features: sections and cards", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender(stubAdminFeatureRequests);

  test("Features leads to group, section and feature pages", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-features'] .sidebar-section-header"
      )
      .hasText("Features");
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_feature_branding']")
      .doesNotExist("features are cards, not sidebar links");

    await click(
      ".sidebar-section-link[data-link-name='admin_ia_section_community']"
    );
    assert.strictEqual(currentURL(), adminFeatureUrl("community"));
    assert
      .dom(".admin-feature-card[data-feature-id='composer']")
      .exists("a feature card");

    await click(
      ".admin-feature-card.--section[data-feature-id='moderation'] .admin-feature-card__link"
    );
    assert.strictEqual(currentURL(), adminFeatureUrl("moderation"));
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_section_community']")
      .hasClass("active");

    await click(
      ".admin-feature-card[data-feature-id='watched-words'] .admin-feature-card__link"
    );
    assert
      .dom(".d-breadcrumbs")
      .hasText(
        /Admin\s*Community\s*Moderation\s*Watched words/,
        "Admin › Community › Moderation › Watched words"
      );
  });

  test("pinned links sit above the sections, outside any section header", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-header"
      )
      .doesNotExist();
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_home']")
      .hasClass("active", "/admin is Home");

    await click(".sidebar-section-link[data-link-name='admin_ia_dashboard']");
    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("dashboard", "highlights")
    );
  });

  test("section page lists that section's features", async function (assert) {
    await visit(adminFeatureUrl("moderation"));

    assert.dom(".d-page-header__title").hasText("Moderation");
    assert
      .dom(".admin-feature-card[data-feature-id='trust-levels']")
      .exists("shows the Trust levels tile");
  });

  test("All features lists the sections with features and can be filtered", async function (assert) {
    await visit("/admin/features");
    assert.true(document.title.startsWith("All features - "));
    assert
      .dom(
        `.admin-feature-list__section-title a[href='/admin/features/community']`
      )
      .exists();
    assert
      .dom(
        `.admin-feature-list__section-title a[href='/admin/features/monetization']`
      )
      .doesNotExist("a section with no features is left out");

    await fillIn(".admin-feature-list__filter", "watched words");
    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("plugins can add a feature to a section", async function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "polls", name: "Polls", icon: "chart-bar" },
      tabs: [{ id: "settings", name: "Settings", settings: ["poll_enabled"] }],
    });

    await visit(adminFeatureUrl("spaces"));
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), adminFeatureUrl("polls", "settings"));
    assert.dom(".d-page-header__title").hasText("Polls");
  });

  test("a group page opened first leaves out features of turned-off plugins", async function (assert) {
    addAdminFeature({
      section: "community",
      item: { id: "gone", name: "Gone", icon: "bolt", plugin: "gone" },
      tabs: [{ id: "gone", route: "adminPlugins.show.gone", plugin: "gone" }],
    });

    await visit(adminFeatureUrl("community"));

    assert.dom(".admin-feature-card[data-feature-id='gone']").doesNotExist();
    assert.dom(".admin-feature-card[data-feature-id='composer']").exists();
  });

  test("a section with one feature opens it", async function (assert) {
    await visit(adminFeatureUrl("spaces"));

    assert.strictEqual(currentURL(), adminFeatureUrl("discussion", "posting"));
    assert.dom(".admin-feature-item[data-feature-id='discussion']").exists();
  });

  test("a group with no features says so", async function (assert) {
    await visit(adminFeatureUrl("monetization"));

    assert.dom(".--admin-feature-section-empty").exists();
    assert.dom(".admin-feature-card").doesNotExist();
  });

  test("shortcut tiles go to the canonical item", async function (assert) {
    addAdminFeature(translationShortcut());
    await visit(adminFeatureUrl("ai"));

    assert
      .dom(
        ".admin-feature-card.--shortcut[data-feature-id='translation'] .admin-feature-card__link"
      )
      .hasAttribute("href", adminFeatureUrl("localization", "ai-translation"));
  });

  test("a shortcut's own URL goes where its tile does", async function (assert) {
    const shortcut = translationShortcut();
    addAdminFeature({
      ...shortcut,
      item: {
        ...shortcut.item,
        canonicalItem: "badges",
        canonicalTab: "settings",
      },
    });
    await visit(adminFeatureUrl("translation"));

    assert.strictEqual(currentURL(), adminFeatureUrl("badges", "settings"));
  });
});
