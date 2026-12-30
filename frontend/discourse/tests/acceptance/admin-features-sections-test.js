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

const groupHeading = (id) =>
  `.sidebar-section-header-link[data-link-name='admin_ia_section_${id}']`;

acceptance("Admin - features: sections and cards", function (needs) {
  needs.user({ admin: true, visibleGroups: [AUTO_GROUPS.admins] });
  setupTabSettings(needs.hooks);
  needs.settings({ enable_command_center: false, navigation_menu: "sidebar" });
  needs.pretender(stubAdminFeatureRequests);

  test("the headings lead to pages of cards and features", async function (assert) {
    await visit("/admin");

    for (const [name, text] of [
      ["customize", "Customize"],
      ["manage", "Manage"],
    ]) {
      assert
        .dom(
          `.sidebar-section[data-section-name='admin-${name}'] .sidebar-section-header`
        )
        .hasText(text);
    }
    assert
      .dom(".sidebar-section-nested .sidebar-section-link")
      .doesNotExist("the groups are closed on Home");

    await click(groupHeading("members"));
    assert.strictEqual(currentURL(), adminFeatureUrl("members"));
    assert.deepEqual(
      [...document.querySelectorAll(".admin-feature-list__section-title")].map(
        (title) => title.textContent.trim()
      ),
      ["Users", "Engagement", "Writing"],
      "Member experience shows Users, Engagement, then Writing"
    );
    assert
      .dom(
        "[data-feature-group='writing'] .admin-feature-card[data-feature-id='composer']"
      )
      .exists("a feature card under its heading");

    await click(groupHeading("moderation"));
    assert.strictEqual(currentURL(), adminFeatureUrl("moderation"));
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_overview_moderation']"
      )
      .hasClass("active");

    await click(
      ".admin-feature-card[data-feature-id='watched-words'] .admin-feature-card__link"
    );
    assert
      .dom(".d-breadcrumbs")
      .hasText(
        /Admin\s*Moderation\s*Watched words/,
        "Admin › Moderation › Watched words"
      );
  });

  test("a group opens to a link per card, one group at a time", async function (assert) {
    const openLinks = () =>
      [
        ...document.querySelectorAll(
          ".sidebar-section-nested .sidebar-section-link"
        ),
      ].map((link) => link.textContent.trim());
    const cards = () =>
      [...document.querySelectorAll(".admin-feature-card__link")].map((card) =>
        card.textContent.trim()
      );

    await visit(adminFeatureUrl("moderation"));
    assert.deepEqual(openLinks(), ["Overview", ...cards()]);
    assert.dom(groupHeading("moderation")).hasAria("expanded", "true");

    await click(groupHeading("appearance"));
    assert.strictEqual(currentURL(), adminFeatureUrl("appearance"));
    assert.deepEqual(openLinks(), ["Overview", ...cards()], "the other closed");
    assert.dom(groupHeading("moderation")).hasAria("expanded", "false");

    await visit(adminFeatureUrl("logo", "mobile"));
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_feature_logo']")
      .hasClass("active", "a feature's link is highlighted on its tabs");
    assert.dom(groupHeading("appearance")).doesNotHaveClass("active");

    await click(groupHeading("appearance"));
    assert.strictEqual(
      currentURL(),
      adminFeatureUrl("logo", "mobile"),
      "closing a group stays on the page"
    );
    assert.deepEqual(openLinks(), []);
    assert
      .dom(groupHeading("appearance"))
      .hasClass("active", "the closed group shows where you are");

    await visit(adminFeatureUrl("logo", "logo"));
    assert.deepEqual(openLinks(), [], "stays closed on the group's pages");

    await click(groupHeading("appearance"));
    assert.strictEqual(currentURL(), adminFeatureUrl("logo", "logo"));
    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_feature_logo']")
      .hasClass("active", "opens again in place");

    await click(groupHeading("appearance"));
    await visit("/admin");
    await click(groupHeading("appearance"));
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_ia_overview_appearance']"
      )
      .hasClass("active", "open again after leaving it");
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

    assert
      .dom(".sidebar-section-link[data-link-name='admin_ia_dashboard']")
      .doesNotExist("Dashboard is a Favorite now");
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
        `.admin-feature-list__section-title a[href='/admin/features/writing']`
      )
      .exists();
    assert
      .dom(
        `.admin-feature-list__section-title a[href='/admin/features/monetization']`
      )
      .doesNotExist("a section with no features is left out");

    await fillIn(
      ".admin-feature-list .d-filter-controls__input",
      "watched words"
    );
    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("plugins can add a feature to a section", async function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "polls", name: "Polls", icon: "chart-bar" },
      tabs: [{ id: "settings", name: "Settings", settings: ["poll_enabled"] }],
    });

    await visit(adminFeatureUrl("community"));
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), adminFeatureUrl("polls", "settings"));
    assert.dom(".d-page-header__title").hasText("Polls");
  });

  test("a group page opened first leaves out features of turned-off plugins", async function (assert) {
    addAdminFeature({
      section: "writing",
      item: { id: "gone", name: "Gone", icon: "bolt", plugin: "gone" },
      tabs: [{ id: "gone", route: "adminPlugins.show.gone", plugin: "gone" }],
    });

    await visit(adminFeatureUrl("writing"));

    assert.dom(".admin-feature-card[data-feature-id='gone']").doesNotExist();
    assert.dom(".admin-feature-card[data-feature-id='composer']").exists();
  });

  test("a section with one feature opens it", async function (assert) {
    addAdminFeature({
      section: "monetization",
      item: { id: "ads", name: "Ads", icon: "rectangle-ad" },
      tabs: [{ id: "settings", name: "Settings", settings: ["title"] }],
    });
    await visit(adminFeatureUrl("monetization"));

    assert.strictEqual(currentURL(), adminFeatureUrl("ads", "settings"));
    assert.dom(".admin-feature-item[data-feature-id='ads']").exists();
  });

  test("Community has Discussions under Channels and Tags under Features", async function (assert) {
    await visit(adminFeatureUrl("community"));

    assert.dom(".d-page-header__title").hasText("Community");
    assert
      .dom(
        "[data-feature-group='community'] .admin-feature-card[data-feature-id='categories']"
      )
      .exists();
    assert
      .dom(
        "[data-feature-group='spaces'] .admin-feature-card[data-feature-id='tags']"
      )
      .exists();
    assert.deepEqual(
      [...document.querySelectorAll(".admin-feature-list__section-title")].map(
        (title) => title.textContent.trim()
      ),
      ["Channels", "Features"]
    );
  });

  test("a group with no features says so", async function (assert) {
    await visit(adminFeatureUrl("monetization"));

    assert.dom(".--admin-feature-section-empty").exists();
    assert.dom(".admin-feature-card").doesNotExist();
  });

  test("features with a heading are grouped under it, others under the section's name", async function (assert) {
    const feature = (id, heading) => ({
      section: "ai",
      item: { id, name: id, heading, icon: "robot", plugin: "discourse-ai" },
      tabs: [{ id: "settings", hasSettings: true }],
    });
    addAdminFeature(feature("triage", "users"));
    addAdminFeature(feature("other"));
    addAdminFeature(feature("models", "themes"));
    addAdminFeature(feature("spam", "users"));
    await visit(adminFeatureUrl("ai"));

    const parts = [
      ...document.querySelectorAll(".admin-feature-list__section"),
    ].map((part) => [
      part.querySelector("h2").textContent.trim(),
      ...[...part.querySelectorAll(".admin-feature-card")].map(
        (card) => card.dataset.featureId
      ),
    ]);
    assert.deepEqual(parts, [
      ["Users", "triage", "spam"],
      ["AI", "other"],
      ["Themes", "models"],
    ]);
  });

  test("shortcut tiles go to the canonical item", async function (assert) {
    addAdminFeature(translationShortcut());
    await visit(adminFeatureUrl("ai"));

    assert
      .dom(
        ".admin-feature-card.--shortcut[data-feature-id='translation'] .admin-feature-card__link"
      )
      .hasAttribute("href", adminFeatureUrl("localization", "languages"));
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
