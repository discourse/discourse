import { click, fillIn, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import { AUTO_GROUPS } from "discourse/lib/constants";
import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  acceptance,
  loggedInUser,
  publishToMessageBus,
} from "discourse/tests/helpers/qunit-helpers";
import I18n from "discourse-i18n";

acceptance("Admin Sidebar - Sections", function (needs) {
  needs.user({
    admin: true,
    visibleGroups: [AUTO_GROUPS.admins],
  });

  let _originalTestTranslations;

  needs.hooks.beforeEach(() => {
    _originalTestTranslations = I18n.translations[I18n.locale].js.test;

    I18n.translations[I18n.locale].js.test = {
      ...(_originalTestTranslations || {}),
      plugin_apple: "Apple plugin",
      plugin_monkey: "Monkey plugin",
      plugin_zebra: "Zebra plugin",
      plugin_discourse_prefix: "Discourse Banana plugin",
    };

    PreloadStore.store("visiblePlugins", [
      {
        name: "apple_plugin",
        humanized_name: "Apple plugin",
        enabled: true,
        description: "Apple plugin description",
        admin_route: {
          location: "apple",
          label: "test.plugin_zebra",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "monkey_plugin",
        humanized_name: "Monkey plugin",
        enabled: true,
        description: "Monkey plugin description",
        admin_route: {
          location: "monkey",
          label: "test.plugin_monkey",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "zebra_plugin",
        humanized_name: "Zebra plugin",
        enabled: true,
        description: "Zebra plugin description",
        admin_route: {
          location: "zebra",
          label: "test.plugin_apple",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
      {
        name: "banana_plugin",
        humanized_name: "Banana plugin",
        enabled: true,
        description: "Banana plugin description",
        admin_route: {
          location: "banana",
          label: "test.plugin_discourse_prefix",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
          enabled: true,
        },
      },
    ]);

    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [],
      })
    );
  });

  needs.hooks.afterEach(() => {
    if (_originalTestTranslations) {
      I18n.translations[I18n.locale].js.test = _originalTestTranslations;
    } else {
      delete I18n.translations[I18n.locale].js.test;
    }
  });

  // parity: sidebar.search.admin
  test("admins get a search box, not a filter", async function (assert) {
    await visit("/admin");

    assert.dom(".sidebar-search").exists();
    assert.dom(".sidebar-filter").doesNotExist();
  });

  // parity: sidebar.sections.default
  test("default sections are loaded", async function (assert) {
    await visit("/admin");

    assert
      .dom(".sidebar-section[data-section-name='admin-root']")
      .exists("root section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-reports']")
      .exists("reports section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-community']")
      .exists("community section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-appearance']")
      .exists("appearance section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-email_settings']")
      .exists("email settings section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-security']")
      .exists("security settings section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-plugins']")
      .exists("plugins section is displayed");
    assert
      .dom(".sidebar-section[data-section-name='admin-advanced']")
      .exists("advanced section is displayed");
  });

  // parity: sidebar.plugins.links
  test("enabled plugin admin routes have links added", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_installed_plugins\"]"
      )
      .exists("the admin plugin route is added to the plugins section");
  });

  // parity: sidebar.plugins.disabled
  test("a plugin that is off has no link", async function (assert) {
    PreloadStore.get("visiblePlugins").find(
      (plugin) => plugin.name === "monkey_plugin"
    ).enabled = false;

    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(".sidebar-section-link[data-link-name='admin_plugin_apple']")
      .exists();
    assert
      .dom(".sidebar-section-link[data-link-name='admin_plugin_monkey']")
      .doesNotExist();
  });

  // parity: sidebar.plugins.links-sorted
  test("plugin links are listed in alphabetical order with Discourse prefix stripped", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    const pluginLinkTexts = findAll(
      ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link[data-link-name^='admin_plugin_'] .sidebar-section-link-content-text"
    ).map((element) => element.textContent.trim());

    // "Discourse Banana plugin" should be displayed as "Banana plugin" (prefix stripped)
    // and sorted alphabetically: Apple, Banana, Monkey, Zebra
    assert.deepEqual(pluginLinkTexts, [
      "Apple plugin",
      "Banana plugin",
      "Monkey plugin",
      "Zebra plugin",
    ]);
  });

  // parity: sidebar.reports.links
  test("Visit reports page", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");
    await click(".sidebar-section-link[data-link-name='admin_all_reports']");

    assert
      .dom(".admin-reports-list .admin-section-landing-item__content")
      .exists({ count: 1 });

    await fillIn(".d-filter-controls__input", "flags");

    assert
      .dom(".admin-reports-list .admin-section-landing-item__content")
      .doesNotExist();

    await click(".sidebar-section-link[data-link-name='admin_login']");
    await click(".sidebar-section-link[data-link-name='admin_all_reports']");

    assert
      .dom(".admin-reports-list .admin-section-landing-item__content")
      .exists({ count: 1 }, "navigating back and forth resets filter");

    await fillIn(".d-filter-controls__input", "activities");

    assert
      .dom(".admin-reports-list .admin-section-landing-item__content")
      .exists({ count: 1 }, "filter is case insensitive");
  });

  // parity: sidebar.review.badge-count
  test("review link is shown in root section and displays badge count", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review']"
      )
      .exists("review link is displayed in the root section");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review'] .sidebar-section-link-content-badge"
      )
      .doesNotExist("badge is not shown when there are no pending reviewables");

    await publishToMessageBus(`/reviewable_counts/${loggedInUser().id}`, {
      reviewable_count: 42,
    });

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link[data-link-name='admin_review'] .sidebar-section-link-content-badge"
      )
      .hasText("42 pending", "displays the pending reviewable count");
  });
});

acceptance("Admin Sidebar - Moderator", function (needs) {
  needs.user({ admin: false, moderator: true });

  // parity: sidebar.filter.moderator
  test("moderators get a filter, not a search box", async function (assert) {
    await visit("/admin");

    assert.dom(".sidebar-filter").exists();
    assert.dom(".sidebar-search").doesNotExist();
  });
});

acceptance("Admin Sidebar - Unseen features", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });

  // parity: sidebar.whats-new.dot
  test("What's new shows a dot while there are unseen features", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_whats_new'] .admin-sidebar-nav-link__dot"
      )
      .exists();
  });
});

acceptance("Admin Sidebar - Optional links on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_gifs: true, enable_form_templates: true });

  // parity: sidebar.optional-links
  test("GIFs and Form templates links show in Appearance when enabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert.dom(".sidebar-section-link[data-link-name='admin_gifs']").exists();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_customize_form_templates']"
      )
      .exists();
  });
});

acceptance("Admin Sidebar - Optional links off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ enable_gifs: false, enable_form_templates: false });

  // parity: sidebar.optional-links
  test("GIFs and Form templates links are hidden when disabled", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert.dom(".sidebar-section-link[data-link-name='admin_logo']").exists();

    assert
      .dom(".sidebar-section-link[data-link-name='admin_gifs']")
      .doesNotExist();
    assert
      .dom(
        ".sidebar-section-link[data-link-name='admin_customize_form_templates']"
      )
      .doesNotExist();
  });
});

function featureRegistry(needs, requests = []) {
  needs.pretender((server, helper) => {
    server.get("/admin/features/registry.json", () => {
      requests.push("registry");
      return helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      });
    });
    server.get("/admin/config/site_settings.json", () =>
      helper.response({ site_settings: [] })
    );
  });
}

const FEATURES_SECTION = ".sidebar-section[data-section-name='admin-features']";

acceptance("Admin Sidebar - Features, new navigation off", function (needs) {
  const requests = [];

  needs.user({ admin: true });
  featureRegistry(needs, requests);

  test("there is no Features section", async function (assert) {
    await visit("/admin");

    assert.dom(FEATURES_SECTION).doesNotExist();
    assert.dom(".sidebar-section[data-section-name='admin-root']").exists();
    assert.deepEqual(requests, [], "the feature data is not loaded");
  });
});

acceptance("Admin Sidebar - Features, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  featureRegistry(needs);

  test("the Features section follows Favorites and opens each group", async function (assert) {
    await visit("/admin");

    const names = [...document.querySelectorAll(".sidebar-section")].map(
      (section) => section.dataset.sectionName
    );
    assert.strictEqual(
      names.indexOf("admin-features"),
      names.indexOf("admin-favorites") + 1
    );
    assert
      .dom(`${FEATURES_SECTION} .sidebar-section-header`)
      .hasText("Features");
    for (const group of ["appearance", "community", "members"]) {
      assert
        .dom(
          `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_${group}']`
        )
        .exists();
    }

    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_members']`
      )
      .hasAttribute("href", "/admin/features/members");

    await click(
      `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_members']`
    );
    assert.dom(".admin-feature-card").exists("opens the group page");
  });

  test("a group's link is active on the pages of its sections and features", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_appearance']`
      )
      .hasClass("active");

    await visit("/admin/features/moderation");

    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_community']`
      )
      .hasClass("active");
    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_appearance']`
      )
      .doesNotHaveClass("active");
  });

  test("a group's link is active on today's pages its features cover", async function (assert) {
    await visit("/admin/reports");

    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_analytics']`
      )
      .hasClass("active");

    await visit("/admin/dashboard");

    assert
      .dom(
        `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_section_analytics']`
      )
      .doesNotHaveClass("active", "the root section links to the dashboard");
  });
});

const OTHER = ".sidebar-section[data-section-name='admin-other']";

function unplacedFeature(needs) {
  needs.hooks.beforeEach(() => {
    addAdminFeature({
      section: "nowhere",
      item: { id: "mine", name: "Mine", icon: "plug" },
      tabs: [{ id: "page", href: "/admin/plugins/mine" }],
    });
  });
}

acceptance("Admin Sidebar - Other, new navigation off", function (needs) {
  needs.user({ admin: true });
  featureRegistry(needs);
  unplacedFeature(needs);

  test("there is no Other section", async function (assert) {
    await visit("/admin");

    assert.dom(OTHER).doesNotExist();
  });
});

acceptance("Admin Sidebar - Other, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  featureRegistry(needs);
  unplacedFeature(needs);

  test("Other follows Features and lists features without a section", async function (assert) {
    await visit("/admin");

    const names = [...document.querySelectorAll(".sidebar-section")].map(
      (section) => section.dataset.sectionName
    );
    assert.strictEqual(
      names.indexOf("admin-other"),
      names.indexOf("admin-features") + 1
    );
    assert.dom(`${OTHER} .sidebar-section-header`).hasText("Other");

    await click(`${OTHER} .sidebar-section-header`);
    assert
      .dom(
        `${OTHER} .sidebar-section-link[data-link-name='admin_ia_feature_mine']`
      )
      .hasAttribute("href", "/admin/plugins/mine");
  });
});

acceptance(
  "Admin Sidebar - Other, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    featureRegistry(needs);
    unplacedFeature(needs);

    test("moderators get no Other section", async function (assert) {
      await visit("/admin");

      assert.dom(OTHER).doesNotExist();
    });
  }
);

function pluginRootLink(needs) {
  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.addAdminSidebarSectionLink("root", {
        name: "plugin_link",
        label: "admin.plugins.title",
        route: "adminPlugins.index",
        icon: "gear",
      });
    });
  });
}

const PLUGIN_ROOT_LINK =
  ".sidebar-section-link[data-link-name='admin_additional_root_plugin_link']";

acceptance(
  "Admin Sidebar - Other, new navigation on, plugin links",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    featureRegistry(needs);
    pluginRootLink(needs);

    test("links plugins add to the root section go to Other", async function (assert) {
      await visit("/admin");

      assert
        .dom(
          `.sidebar-section[data-section-name='admin-root'] ${PLUGIN_ROOT_LINK}`
        )
        .doesNotExist();
      await click(`${OTHER} .sidebar-section-header`);
      assert.dom(`${OTHER} ${PLUGIN_ROOT_LINK}`).exists();
    });
  }
);

acceptance(
  "Admin Sidebar - Features, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    featureRegistry(needs);

    test("moderators get Moderation's features directly", async function (assert) {
      await visit("/admin");

      const links = [
        ...document.querySelectorAll(
          `${FEATURES_SECTION} .sidebar-section-link`
        ),
      ].map((link) => link.dataset.linkName);
      assert.deepEqual(links, [
        "admin_ia_feature_logs-and-screening",
        "admin_ia_feature_watched-words",
        "admin_ia_feature_groups",
        "admin_ia_feature_reports",
        "admin_ia_feature_problem-checks",
      ]);
      assert
        .dom(
          `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_feature_groups']`
        )
        .hasAttribute("href", "/admin/features/members/groups");
    });

    test("a feature's link is active on today's pages it covers", async function (assert) {
      await visit("/admin/reports");

      assert
        .dom(
          `${FEATURES_SECTION} .sidebar-section-link[data-link-name='admin_ia_feature_reports']`
        )
        .hasClass("active");
      assert
        .dom(`${FEATURES_SECTION} .sidebar-section-link.active`)
        .exists({ count: 1 });
    });
  }
);

const ROOT_SECTION = ".sidebar-section[data-section-name='admin-root']";

const rootLinks = () =>
  [...document.querySelectorAll(`${ROOT_SECTION} .sidebar-section-link`)].map(
    (link) => link.dataset.linkName
  );

acceptance("Admin Sidebar - Root, new navigation off", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  featureRegistry(needs);

  test("admins get today's root section", async function (assert) {
    await visit("/admin");

    assert.deepEqual(rootLinks(), [
      "admin_home",
      "admin_users",
      "admin_groups",
      "admin_all_site_settings",
      "admin_review",
      "admin_whats_new",
      "admin_upcoming_changes",
    ]);
    assert
      .dom(`${ROOT_SECTION} .admin-sidebar-nav-link__dot`)
      .exists({ count: 1 }, "only What's new has the dot");
  });
});

acceptance(
  "Admin Sidebar - Root, new navigation off, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    featureRegistry(needs);

    test("moderators get today's root section", async function (assert) {
      await visit("/admin");

      assert.deepEqual(rootLinks(), [
        "admin_home",
        "admin_users",
        "admin_groups",
        "admin_review",
        "admin_whats_new",
      ]);
    });
  }
);

acceptance("Admin Sidebar - Root, new navigation on", function (needs) {
  needs.user({ admin: true, has_unseen_features: true });
  needs.settings({ admin_new_navigation: true });
  featureRegistry(needs);

  test("admins' root section pins Home and the dashboard", async function (assert) {
    await visit("/admin");

    assert.deepEqual(rootLinks(), ["admin_home", "admin_dashboard"]);
    assert
      .dom(
        `${ROOT_SECTION} [data-link-name='admin_home'] .admin-sidebar-nav-link__dot`
      )
      .exists("Home has the Updates dot");
  });
});

acceptance(
  "Admin Sidebar - Root, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    featureRegistry(needs);

    test("moderators' root section pins Home, the dashboard, Review and Users", async function (assert) {
      await visit("/admin");

      assert.deepEqual(rootLinks(), [
        "admin_home",
        "admin_dashboard",
        "admin_review",
        "admin_users",
      ]);
      assert
        .dom(`.sidebar-section-link[data-link-name='admin_groups']`)
        .doesNotExist("Groups is only under Features");
      assert
        .dom(`${FEATURES_SECTION} [data-link-name='admin_ia_feature_groups']`)
        .exists();
    });
  }
);

acceptance("Admin Sidebar - Sections - Plugin API", function (needs) {
  needs.user({
    admin: true,
    visibleGroups: [AUTO_GROUPS.admins],
  });

  needs.hooks.beforeEach(() => {
    withPluginApi((api) => {
      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link",
        label: "admin.plugins.title",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_no_route_or_href",
        label: "admin.plugins.title",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_no_label_or_text",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addAdminSidebarSectionLink("root", {
        name: "test_section_link_invalid_label",
        label: "blahblah.i18n",
        route: "adminPlugins.index",
        icon: "gear",
      });

      api.addCommunitySectionLink(
        {
          name: "primary",
          route: "discovery.unread",
          title: "Link in primary",
          text: "Link in primary",
        },
        false
      );

      api.addCommunitySectionLink(
        {
          name: "secondary",
          route: "discovery.unread",
          title: "Link in secondary",
          text: "Link in secondary",
        },
        true
      );
    });
  });

  // parity: sidebar.plugin-api.section-link
  test("additional valid links can be added to a section with the plugin API", async function (assert) {
    await visit("/admin");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_additional_root_test_section_link\"]"
      )
      .exists("link is appended to the root section");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_additional_root_test_section_link_no_route_or_href\"]"
      )
      .doesNotExist(
        "invalid link that has no route or href is not appended to the root section"
      );

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_additional_root_test_section_link_no_label_or_text\"]"
      )
      .doesNotExist(
        "invalid link that has no label or text is not appended to the root section"
      );

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_additional_root_test_section_link_invalid_label\"]"
      )
      .doesNotExist(
        "invalid link with an invalid I18n key is not appended to the root section"
      );
  });

  // parity: sidebar.plugin-api.community-links
  test("community section links are added to primary and secondary sections with the plugin API", async function (assert) {
    await visit("/");

    assert
      .dom(
        "#sidebar-section-content-community .sidebar-section-link[data-link-name='primary']"
      )
      .exists();
    assert
      .dom(
        "#sidebar-section-content-community .sidebar-section-link[data-link-name='secondary']"
      )
      .doesNotExist();

    await click(".sidebar-more-section-trigger");

    assert
      .dom(
        "sidebar-more-section-content .sidebar-section-link[data-link-name='primary']"
      )
      .doesNotExist();
    assert
      .dom(
        ".sidebar-more-section-content .sidebar-section-link[data-link-name='secondary']"
      )
      .exists();
  });
});

acceptance("Admin Sidebar - Plugin Icons", function (needs) {
  needs.user({
    admin: true,
    visibleGroups: [AUTO_GROUPS.admins],
  });

  needs.hooks.beforeEach(() => {
    PreloadStore.store("visiblePlugins", [
      {
        name: "discourse-calendar",
        admin_route: {
          location: "discourse-calendar",
          label: "discourse_calendar.title",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
        },
        enabled: true,
      },
      {
        name: "discourse-akismet",
        admin_route: {
          location: "discourse-akismet",
          label: "discourse_akismet.title",
          full_location: "adminPlugins.show",
          use_new_show_route: true,
        },
        enabled: true,
      },
    ]);

    pretender.get("/admin/config/site_settings.json", () =>
      response({
        site_settings: [],
      })
    );
  });

  // parity: sidebar.plugin-icon
  test("plugin icon can be set via plugin API", async function (assert) {
    withPluginApi((api) => {
      api.setAdminPluginIcon("discourse-calendar", "rocket");
    });

    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link-wrapper[data-list-item-name='admin_plugin_discourse-calendar'] .d-icon-rocket"
      )
      .exists("custom plugin icon is displayed");
  });

  // parity: sidebar.plugin-icon.default
  test("plugin without custom icon shows default gear icon", async function (assert) {
    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link-wrapper[data-list-item-name='admin_plugin_discourse-akismet'] .d-icon-gear"
      )
      .exists("default gear icon is displayed when no custom icon is set");
  });

  // parity: sidebar.plugin-icon.default
  test("setAdminPluginIcon with falsy icon is ignored and keeps default gear icon", async function (assert) {
    const stub = sinon.stub(console, "warn");

    withPluginApi((api) => {
      api.setAdminPluginIcon("discourse-calendar", "");
    });

    assert.true(stub.calledWith("", "An icon must be provided!"));

    await visit("/admin");
    await click(".sidebar-toggle-all-sections");

    assert
      .dom(
        ".sidebar-section[data-section-name='admin-plugins'] .sidebar-section-link-wrapper[data-list-item-name='admin_plugin_discourse-calendar'] .d-icon-gear"
      )
      .exists("default gear icon is displayed when falsy icon is provided");

    stub.restore();
  });
});

let _locale;
acceptance(
  "Admin Sidebar - Sections - Plugin API - Translation Fallbacks",
  function (needs) {
    needs.user({
      admin: true,
      visibleGroups: [AUTO_GROUPS.admins],
    });

    needs.hooks.beforeEach(() => {
      _locale = I18n.locale;
      I18n.locale = "fr_FOO";

      withPluginApi((api) => {
        api.addAdminSidebarSectionLink("root", {
          name: "test_section_link",
          label: "admin.plugins.title",
          route: "adminPlugins.index",
          icon: "gear",
        });
      });
    });

    needs.hooks.afterEach(() => {
      I18n.locale = _locale;
    });

    // parity: sidebar.plugin-api.untranslated-fallback
    test("valid links that are yet to be translated can be added to a section with the plugin API because of I18n fallback", async function (assert) {
      await visit("/admin");

      assert
        .dom(
          ".sidebar-section[data-section-name='admin-root'] .sidebar-section-link-wrapper[data-list-item-name=\"admin_additional_root_test_section_link\"]"
        )
        .exists("link is appended to the root section");
    });
  }
);
