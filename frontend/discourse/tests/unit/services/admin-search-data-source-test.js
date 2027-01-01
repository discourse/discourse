import { getOwner } from "@ember/owner";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  PageLinkFormatter,
  SettingLinkFormatter,
  UpcomingChangeLinkFormatter,
} from "discourse/admin/services/admin-search-data-source";
import getURL from "discourse/lib/get-url";
import PreloadStore from "discourse/lib/preload-store";
import { ADMIN_NAV_MAP } from "discourse/lib/sidebar/admin-nav-map";
import adminSearchFixtures from "discourse/tests/fixtures/admin-search-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import {
  logIn,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import I18n, { i18n } from "discourse-i18n";

// NOTE: This test relies on `/admin/search/all.json` from admin-search-fixtures.js

function fabricateVisiblePlugins() {
  return [
    {
      admin_route: {
        auto_generated: false,
        full_location: "adminPlugins.show",
        label: "chat.admin.title",
        location: "chat",
        use_new_show_route: true,
      },
      description:
        "Adds chat functionality to your site so it can natively support both long-form and short-form communication needs of your online community",
      enabled: true,
      name: "chat",
      humanized_name: "Chat",
    },
    {
      name: "discourse-new-features-feeds",
      humanized_name: "New features feeds",
      admin_route: {
        location: "discourse-new-features-feeds",
        label: "new_feature_feeds.sidebar_plugin_name",
        use_new_show_route: true,
        auto_generated: false,
        full_location: "adminPlugins.show",
      },
      enabled: true,
      description:
        "Create feeds for new feature notices consumed by other Discourse instances.",
    },
    {
      name: "discourse-calendar",
      humanized_name: "Calendar",
      enabled: true,
      admin_route: {
        auto_generated: false,
        // Dummy value so the router works, usually this is `adminPlugins.calendar`
        full_location: "adminPlugins.show",
        label: "admin.calendar",
        // Dummy value so the router works, usually this is `calendar`
        location: "index",
        use_new_show_route: false,
      },
      description:
        "Adds the ability to create a dynamic calendar with events in a topic.",
    },
    {
      name: "badplugin",
      humanized_name: "Badplugin",
      admin_route: {
        location: "blahblahnogood",
        label: "badplugin.title",
        use_new_show_route: true,
        auto_generated: true,
        full_location: "somemesseduproute",
      },
      enabled: true,
      description: "Does things",
    },
  ];
}

module("Unit | Service | AdminSearchDataSource", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    logIn(getOwner(this));
    updateCurrentUser({ admin: true });
    this.subject = getOwner(this).lookup("service:admin-search-data-source");
    this.adminNavManager = getOwner(this).lookup("service:admin-nav-manager");
  });

  test("buildMap - is a noop if already cached", async function (assert) {
    await this.subject.buildMap();
    sinon.stub(PreloadStore, "get");
    await this.subject.buildMap();
    assert.false(PreloadStore.get.called);
  });

  test("overlapping index loads produce one request and one result per page", async function (assert) {
    const indexPath = "/admin/search/all.json";
    let requests = 0;
    pretender.get(indexPath, () => {
      requests++;
      return response(adminSearchFixtures[indexPath]);
    });

    await Promise.all([this.subject.buildMap(), this.subject.buildMap()]);

    const dashboardResults = this.subject
      .search("dashboard")
      .filter((result) => result.url === "/admin");
    assert.strictEqual(requests, 1, "both callers share the index request");
    assert.strictEqual(dashboardResults.length, 1, "the page appears once");
  });

  test("retrying after a network failure lists each page once", async function (assert) {
    const indexPath = "/admin/search/all.json";
    pretender.get(indexPath, (request) => {
      request.onerror();
      return response(0, {});
    });
    await assert.rejects(this.subject.buildMap(), "the first request fails");

    pretender.get(indexPath, () => response(adminSearchFixtures[indexPath]));
    await this.subject.buildMap();

    const dashboardResults = this.subject
      .search("dashboard")
      .filter((result) => result.url === "/admin");
    assert.strictEqual(dashboardResults.length, 1, "the page appears once");
  });

  test("retrying after an incomplete index response discards partial results", async function (assert) {
    const indexPath = "/admin/search/all.json";
    const searchIndex = adminSearchFixtures[indexPath];
    pretender.get(indexPath, () =>
      response({ ...searchIndex, upcoming_changes: null })
    );
    await assert.rejects(this.subject.buildMap(), "the incomplete index fails");

    pretender.get(indexPath, () => response(searchIndex));
    await this.subject.buildMap();

    const dashboardResults = this.subject
      .search("dashboard")
      .filter((result) => result.url === "/admin");
    assert.strictEqual(dashboardResults.length, 1, "the page appears once");
  });

  test("buildMap - makes a key/value object of preloaded plugins, excluding disabled and invalid ones", async function (assert) {
    PreloadStore.store("visiblePlugins", fabricateVisiblePlugins());
    await this.subject.buildMap();
    assert.deepEqual(Object.keys(this.subject.plugins), [
      "chat",
      "discourse-new-features-feeds",
    ]);
    assert.deepEqual(
      this.subject.plugins["chat"],
      fabricateVisiblePlugins()[0]
    );
  });

  test("buildMap - uses adminNavManager to build up a list of page links including sub-pages", async function (assert) {
    await this.subject.buildMap();

    assert.true(
      this.subject.pageDataSourceItems.length >
        this.adminNavManager.filteredNavMap.length
    );

    assert.deepEqual(this.subject.pageDataSourceItems[0], {
      label: "Dashboard",
      url: "/admin",
      keywords:
        " /admin dashboard the dashboard provides a snapshot of your community’s health, including traffic, user activity, and other key metrics",
      type: "page",
      icon: "house",
      description:
        "The dashboard provides a snapshot of your community’s health, including traffic, user activity, and other key metrics",
    });

    assert.notStrictEqual(
      this.subject.pageDataSourceItems.find(
        (page) => page.url === "/admin/backups/logs"
      ),
      null
    );
  });

  test("buildMap - Dashboard opens its own page in the new navigation, where /admin is Home", async function (assert) {
    getOwner(this).lookup("service:site-settings").admin_new_navigation = true;
    await this.subject.buildMap();

    const [dashboard] = this.subject.pageDataSourceItems;
    assert.strictEqual(dashboard.label, i18n("admin.dashboard.title"));
    assert.strictEqual(dashboard.url, "/admin/dashboard");
  });

  test("buildMap - labels are correct for top-level, second-level, and third-level nav", async function (assert) {
    await this.subject.buildMap();

    const firstPage = this.subject.pageDataSourceItems.find(
      (page) => page.url === "/admin"
    );

    assert.notStrictEqual(firstPage, undefined, "top-level page exists");
    assert.strictEqual(
      firstPage.label,
      i18n("admin.dashboard.title"),
      "top-level label is correct e.g. Dashboard"
    );

    const secondPage = this.subject.pageDataSourceItems.find(
      (page) => page.url === "/admin/config/flags"
    );

    assert.notStrictEqual(secondPage, undefined, "second-level page exists");
    assert.strictEqual(
      secondPage.label,
      i18n("admin.config_sections.community.title") +
        " > " +
        i18n("admin.config.flags.title"),
      "second-level label is correct e.g. Community > Flags"
    );

    const thirdPage = this.subject.pageDataSourceItems.find(
      (page) => page.url === "/admin/backups/logs"
    );

    assert.notStrictEqual(thirdPage, undefined, "third-level page exists");
    assert.strictEqual(
      thirdPage.label,
      i18n("admin.config_sections.advanced.title") +
        " > " +
        i18n("admin.config.backups.title") +
        " > " +
        i18n("admin.config.backups.sub_pages.logs.title"),
      "third-level label is correct e.g. Advanced > Backups > Logs"
    );
  });

  test("search - returns empty array if the search term is too small", async function (assert) {
    await this.subject.buildMap();
    assert.deepEqual(this.subject.search("a"), []);
  });

  test("search - prioritize whole word matches", async function (assert) {
    await this.subject.buildMap();
    let results = this.subject.search("anonym");
    assert.deepEqual(results[0].label, "Anonymous Browser Pageviews");
  });

  test("search - prioritize beginning of label", async function (assert) {
    await this.subject.buildMap();
    let results = this.subject.search("about your title");
    assert.deepEqual(results[0].label, "About your site > Title");
  });

  test("search - matches 3-character keywords like acronyms", async function (assert) {
    this.subject.componentDataSourceItems = [];
    this.subject.reportDataSourceItems = [];
    this.subject.themeDataSourceItems = [];
    this.subject.settingDataSourceItems = [];
    this.subject.pageDataSourceItems = [
      {
        description: "Tools and MCP servers",
        icon: "gear",
        keywords: "mcp mcp server model context protocol",
        label: "Plugins > Tools",
        type: "page",
        url: "/admin/plugins/discourse-ai/ai-tools",
      },
      {
        description: "Unrelated page",
        icon: "gear",
        keywords: "something else entirely",
        label: "Other Page",
        type: "page",
        url: "/admin/other",
      },
    ];
    let results = this.subject.search("mcp");
    assert.strictEqual(results.length, 1);
    assert.strictEqual(results[0].label, "Plugins > Tools");
  });

  // parity: search.page-keywords
  test("search - finds pages by each of their nav map keywords", async function (assert) {
    await this.subject.buildMap();
    const keys = ADMIN_NAV_MAP.flatMap(function collect(item) {
      return [item.keywords, ...(item.links ?? []).flatMap(collect)];
    }).filter(Boolean);

    assert.true(keys.length > 0, "the nav map has keywords");
    for (const key of keys) {
      const words = i18n(key).toLowerCase().split("|");
      const page = this.subject.pageDataSourceItems.find((item) =>
        item.keywords.startsWith(words.join(" "))
      );
      assert.notStrictEqual(page, undefined, `a page carries ${key}`);
      for (const word of words) {
        assert.true(
          this.subject.search(word).some((result) => result.url === page?.url),
          `"${word}" finds ${page?.url}`
        );
      }
    }
  });

  test("search - matches whole words in non-Latin scripts", function (assert) {
    this.subject.settingDataSourceItems = [
      { label: "Теги", keywords: "стиль теги" },
      { label: "Хештеги", keywords: "стиль хештеги" },
    ];

    const results = this.subject.search("теги стиль");

    assert.deepEqual(
      results.map((result) => result.label),
      ["Теги"],
      "теги matches a separate word but not the suffix of хештеги"
    );
  });

  test("search - prioritize pages", async function (assert) {
    this.subject.componentDataSourceItems = [];
    this.subject.reportDataSourceItems = [];
    this.subject.themeDataSourceItems = [];
    this.subject.upcomingChangeDataSourceItems = [];
    this.subject.pageDataSourceItems = [
      {
        description: "first page",
        icon: "house",
        keywords: "exact settings",
        label: "Page about whatever",
        type: "page",
        url: "/admin",
      },
    ];
    this.subject.settingDataSourceItems = [
      {
        description: "first setting",
        icon: "house",
        keywords: "exact settings",
        label: "exact setting",
        type: "setting",
        url: "/admin",
      },
    ];
    let results = this.subject.search("exact      setting");
    assert.deepEqual(results[0].label, "Page about whatever");
  });

  test("urlForSetting - resolves a setting's primary area to its config page", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({ setting: "title", primaryArea: "about" }),
      "/admin/config/about?filter=title"
    );
  });

  test("urlForSetting - appends /settings for multi-tabbed area pages", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({
        setting: "allow_flagging",
        primaryArea: "flags",
      }),
      "/admin/config/flags/settings?filter=allow_flagging"
    );
  });

  test("urlForSetting - resolves a setting's category when it has no area", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({
        setting: "min_post_length",
        category: "security",
      }),
      "/admin/config/security?filter=min_post_length"
    );
  });

  test("urlForSetting - prefers the area over the category", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({
        setting: "title",
        primaryArea: "about",
        category: "security",
      }),
      "/admin/config/about?filter=title"
    );
  });

  test("urlForSetting - falls back to the all-settings page when nothing matches", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({ setting: "some_unmapped_setting" }),
      "/admin/site_settings/category/all_results?filter=some_unmapped_setting"
    );
  });

  test("urlForSetting - works without buildMap having been called", function (assert) {
    assert.strictEqual(
      this.subject.urlForSetting({ setting: "title", primaryArea: "about" }),
      "/admin/config/about?filter=title"
    );
  });
});

module(
  "Unit | Service | AdminSearchDataSource | PageLinkFormatter",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function () {
      this.router = getOwner(this).lookup("service:router");
    });

    test("url is correct based on href/route/route models", function (assert) {
      const navMapSection = {
        label: "admin.config_sections.account.title",
        name: "root",
      };
      let link = {
        route: "admin.dashboard",
      };
      let formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(formatter.format().url, "/admin");

      link = {
        route: "adminConfig.flags.edit",
        routeModels: [{ flag_id: 1 }],
      };
      formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(formatter.format().url, "/admin/config/flags/1");

      link = {
        href: "/admin/something",
      };
      formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(formatter.format().url, "/admin/something");
    });

    test("label is correct based on section label, link label, and parent label", async function (assert) {
      const navMapSection = {
        label: "admin.config_sections.account.title",
        name: "root",
      };
      let link = {
        label: "admin.config.backups.title",
      };
      let formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(
        formatter.format().label,
        i18n(navMapSection.label) + " > " + i18n(link.label),
        "link uses the section label and link label"
      );

      link = {
        label: "admin.config.backups.sub_pages.logs.title",
      };
      formatter = new PageLinkFormatter(
        this.router,
        navMapSection,
        link,
        i18n(navMapSection.label) + " > " + i18n("admin.config.backups.title")
      );
      assert.deepEqual(
        formatter.format().label,
        i18n(navMapSection.label) +
          " > " +
          i18n("admin.config.backups.title") +
          " > " +
          i18n(link.label),
        "link uses the parent label and link label for sub-pages, since the section label is already included in the parent label"
      );

      link = {
        text: "Already translated",
      };
      formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(
        formatter.format().label,
        i18n(navMapSection.label) + " > " + "Already translated",
        "link uses the text property if available"
      );
    });

    test("keywords are correct using the link keywords, url, label, and description", async function (assert) {
      const navMapSection = {
        label: "admin.config_sections.account.title",
        name: "root",
      };
      let link = {
        label: "admin.config.flags.title",
        description: "admin.config.flags.header_description",
        route: "admin.dashboard",
        keywords: "admin.config.flags.keywords",
      };

      let formatter = new PageLinkFormatter(this.router, navMapSection, link);
      assert.deepEqual(
        formatter.format().keywords,
        `flag review spam illegal /admin ${i18n("admin.config_sections.account.title").toLowerCase()} ${i18n("admin.config.flags.title").toLowerCase()} ${i18n("admin.config.flags.header_description").toLowerCase()}`
      );
    });

    test("passes basePath when translating description keys", function (assert) {
      const navMapSection = {
        label: "admin.config_sections.community.title",
        name: "community",
      };
      const link = {
        label: "admin.config.about.title",
        description: "admin.config.about.header_description",
        route: "adminConfig.about",
      };

      const wasTesting = I18n.testing;
      I18n.testing = true;
      try {
        const formatted = new PageLinkFormatter(
          this.router,
          navMapSection,
          link
        ).format();
        assert.strictEqual(
          formatted.description,
          i18n("admin.config.about.header_description", {
            basePath: getURL(""),
          }),
          "interpolates basePath in page description"
        );
      } finally {
        I18n.testing = wasTesting;
      }
    });
  }
);

module(
  "Unit | Service | AdminSearchDataSource | SettingLinkFormatter",
  function (hooks) {
    setupTest(hooks);

    hooks.beforeEach(function () {
      this.router = getOwner(this).lookup("service:router");

      const visiblePlugins = fabricateVisiblePlugins();

      this.plugins = {
        chat: visiblePlugins[0],
        "discourse-new-features-feeds": visiblePlugins[1],
        "discourse-calendar": visiblePlugins[2],
      };
    });

    test("label is correct for a setting that comes from a plugin", async function (assert) {
      let setting = {
        plugin: "chat",
        setting: "enable_chat",
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        {}
      );
      assert.deepEqual(
        formatter.format().label,
        i18n("chat.admin.title") + " > " + setting.humanized_name,
        "label uses the plugin admin route label and setting name"
      );
    });

    test("label is correct for a setting that has a primary area", async function (assert) {
      let setting = {
        setting: "enable_chat",
        primary_area: "about",
      };
      const settingPageMap = {
        categores: {},
        areas: { about: "/admin/plugins/chat/settings" },
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        settingPageMap
      );
      assert.deepEqual(
        formatter.format().label,
        i18n("admin.config.about.title") + " > " + setting.humanized_name,
        "label uses the primary area and setting name"
      );
    });

    test("label is correct for a setting that just belongs to a category", async function (assert) {
      let setting = {
        setting: "enable_chat",
        category: "required",
      };
      const settingPageMap = {
        categories: { required: "/admin/plugins/chat" },
        areas: {},
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        settingPageMap
      );
      assert.deepEqual(
        formatter.format().label,
        i18n("admin.site_settings.categories.required") +
          " > " +
          setting.humanized_name,
        "label uses the category and setting name"
      );
    });

    test("url is correct for a setting that belongs to a plugin", async function (assert) {
      let setting = {
        plugin: "chat",
        setting: "enable_chat",
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        {}
      );
      assert.deepEqual(
        formatter.format().url,
        "/admin/plugins/chat/settings?filter=enable_chat",
        "url uses the plugin admin route location and setting"
      );
    });

    test("url is correct for a setting that belongs to a plugin not using the new show page", async function (assert) {
      let setting = {
        plugin: "discourse-calendar",
        setting: "discourse_events_enabled",
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        {}
      );
      assert.deepEqual(
        formatter.format().url,
        "/admin/site_settings/category/discourse_calendar?filter=discourse_events_enabled",
        "url uses the admin site settings category and setting"
      );
    });

    test("url is correct for a setting that has a primary area", async function (assert) {
      let setting = {
        setting: "enable_chat",
        primary_area: "about",
      };
      const settingPageMap = {
        categores: {},
        areas: { about: "/admin/plugins/chat/settings" },
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        settingPageMap
      );
      assert.deepEqual(
        formatter.format().url,
        "/admin/plugins/chat/settings?filter=enable_chat",
        "url uses the primary area and setting"
      );
    });

    test("url is correct for a setting that only belongs to a category", async function (assert) {
      let setting = {
        setting: "enable_chat",
        category: "required",
      };
      const settingPageMap = {
        categories: { required: "/admin/plugins/chat" },
        areas: {},
      };
      let formatter = new SettingLinkFormatter(
        this.router,
        setting,
        this.plugins,
        settingPageMap
      );
      assert.deepEqual(
        formatter.format().url,
        "/admin/plugins/chat?filter=enable_chat",
        "url uses the category and setting"
      );
    });
  }
);

module(
  "Unit | Service | AdminSearchDataSource | UpcomingChangeLinkFormatter",
  function () {
    test("format returns correct label, description, url, keywords, type, and icon", function (assert) {
      const upcomingChange = {
        humanized_name: "New upload limits",
        description: "Upload limits are changing to improve security",
        setting: "max_upload_size",
      };

      const result = new UpcomingChangeLinkFormatter(upcomingChange).format();

      assert.strictEqual(result.label, "New upload limits");
      assert.strictEqual(
        result.description,
        "Upload limits are changing to improve security"
      );
      assert.strictEqual(
        result.url,
        "/admin/config/upcoming-changes?changeNamesFilter=max_upload_size"
      );
      assert.strictEqual(result.type, "upcoming_change");
      assert.strictEqual(result.icon, "flask");
      assert.true(result.keywords.includes("new upload limits"));
      assert.true(result.keywords.includes("max_upload_size"));
    });
  }
);
