import { click, currentURL, fillIn, focus, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { adminIaMapSections } from "discourse/admin/lib/admin-ia-sections";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function breadcrumbLabels() {
  return [...document.querySelectorAll(".d-breadcrumbs__item")].map((item) =>
    item.textContent.trim()
  );
}

function colorPalettes(server, helper) {
  server.get("/admin/config/colors", () =>
    helper.response({ palettes: [], extras: {} })
  );
}

function featureData(needs) {
  needs.pretender((server, helper) => {
    colorPalettes(server, helper);
    server.get("/admin/config/category-management/categories", () =>
      helper.response({ categories: [], has_more: false })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
    server.get("/admin/config/site_settings.json", () =>
      helper.response({
        site_settings: [
          { setting: "enable_badges", value: true, type: "bool" },
        ],
      })
    );
  });
}

acceptance("Admin - features, new navigation off", function (needs) {
  const permalinkPaths = [];
  const summaryRequests = [];

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    permalinkPaths.length = 0;
    summaryRequests.length = 0;
  });
  needs.pretender((server, helper) => {
    colorPalettes(server, helper);
    server.get("/admin/problem_checks.json", () => helper.response([]));
    server.get("/admin/feature-summaries/:id", (request) => {
      summaryRequests.push(request.url);
      return helper.response({});
    });
    server.get("/permalink-check.json", (request) => {
      permalinkPaths.push(request.queryParams.path);

      if (request.queryParams.path === "/admin/features/moved") {
        return helper.response({
          found: true,
          internal: true,
          target_url: "/faq",
        });
      }

      return helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      });
    });
  });

  test("today's pages keep their own breadcrumbs", async function (assert) {
    await visit("/admin/config/colors");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      i18n("admin.config.color_palettes.title"),
    ]);

    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      i18n("admin.config.watched_words.title"),
    ]);
  });

  test("a feature page URL is handled like any unknown admin URL", async function (assert) {
    await visit("/admin/no-such-page");

    assert.dom(".page-not-found").exists("an unknown admin URL is not found");
    assert.dom(".admin-contents").doesNotExist();
    assert.strictEqual(currentURL(), "/admin/no-such-page");

    await visit("/admin/features/appearance/branding/logo?filter=x");

    assert.dom(".page-not-found").exists("a feature page URL is not found");
    assert.dom(".admin-contents").doesNotExist();
    assert.dom(".admin-feature-list").doesNotExist();
    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".error-page").doesNotExist();
    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo?filter=x",
      "keeps the URL"
    );
    assert.deepEqual(permalinkPaths, [
      "/admin/no-such-page",
      "/admin/features/appearance/branding/logo?filter=x",
    ]);
  });

  test("a permalink for a feature page URL still applies", async function (assert) {
    await visit("/admin/features/moved");

    assert.strictEqual(currentURL(), "/faq");
  });

  test("no page loads a feature's Overview", async function (assert) {
    await visit("/admin/problem-checks");

    assert.dom(".admin-problem-checks").exists("today's page");
    assert.dom(".admin-feature-overview").doesNotExist();

    await visit("/admin/features/advanced/problem-checks/overview");

    assert.dom(".page-not-found").exists();
    assert.dom(".admin-feature-overview").doesNotExist();
    assert.deepEqual(summaryRequests, [], "no summary is requested");
  });
});

acceptance("Admin - features, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  featureData(needs);

  test("All features lists the sections and can be filtered", async function (assert) {
    await visit("/admin/features");

    assert.true(document.title.startsWith("All features - "));
    assert.dom(".admin-feature-list__section").exists();

    await fillIn(
      ".admin-feature-list .d-filter-controls__input",
      "watched words"
    );

    assert.dom(".admin-feature-card").exists({ count: 1 });
    assert.dom(".admin-feature-card[data-feature-id='watched-words']").exists();
  });

  test("a section page lists its features", async function (assert) {
    await visit("/admin/features/moderation");

    assert.dom(".d-page-header__title").hasText("Moderation");
    assert.dom(".admin-feature-card[data-feature-id='trust-levels']").exists();
  });

  test("a feature with an enabling setting can be switched on and off", async function (assert) {
    await visit("/admin/features/members");

    assert
      .dom(
        ".admin-feature-card[data-feature-id='badges'] .admin-feature-toggle[data-setting='enable_badges']"
      )
      .exists();
    assert
      .dom(".admin-feature-card[data-feature-id='users'] .admin-feature-toggle")
      .doesNotExist();

    await visit("/admin/features/members/badges/settings");

    assert
      .dom(".d-page-header .admin-feature-toggle[data-setting='enable_badges']")
      .exists();
  });

  test("a feature opens on its first tab, with its other tabs", async function (assert) {
    await visit("/admin/features/appearance");
    await click(
      ".admin-feature-card[data-feature-id='branding'] .admin-feature-card__link"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/logo"
    );
    assert.dom(".d-page-header__title").hasText("Branding");
    assert.deepEqual(
      [...document.querySelectorAll(".admin-feature-item__tab")].map(
        (tab) => tab.dataset.tabId
      ),
      ["logo", "mobile", "email-and-social", "fonts", "color-palettes"]
    );
    assert.dom(".admin-feature-tab[data-tab-id='logo']").exists();

    await click(".admin-feature-item__tab[data-tab-id='fonts'] a");

    assert.strictEqual(
      currentURL(),
      "/admin/features/appearance/branding/fonts"
    );
    assert.true(document.title.startsWith("Fonts - Branding - "));
    assert.strictEqual(
      this.owner.lookup("service:document-title").pageTitle,
      "Branding",
      "the phone's header names the feature"
    );
  });

  test("a tab chosen by keyboard keeps the focus", async function (assert) {
    await visit("/admin/features/appearance/branding/logo");

    const fonts = ".admin-feature-item__tab[data-tab-id='fonts'] a";
    await focus(fonts);
    await click(fonts);

    assert.dom(fonts).isFocused();
  });

  test("a page under a tab is titled by the tab, unless it has its own title", async function (assert) {
    await visit("/admin/features/community/composer/form-templates/new");
    assert.true(
      document.title.startsWith("Form templates - Composer - Admin - "),
      document.title
    );

    await visit("/admin/features/members/user-fields/user-fields/new");
    assert.true(
      document.title.startsWith(
        `${i18n("admin.user_fields.new_header")} - Admin - `
      ),
      document.title
    );
  });

  test("a feature with an Overview opens on it", async function (assert) {
    pretender.get("/admin/feature-summaries/problem-checks.json", () =>
      response({
        status: { state: "error", label: "2 problems need attention" },
        numbers: [
          {
            heading: "Problems",
            items: [
              {
                label: "High priority",
                value: 2,
                url: "/admin/features/advanced/problem-checks/problems",
              },
            ],
          },
        ],
      })
    );

    await visit("/admin/features/advanced/problem-checks");

    assert.strictEqual(
      currentURL(),
      "/admin/features/advanced/problem-checks/overview"
    );
    assert
      .dom(".admin-feature-tab[data-tab-id='overview'] .admin-feature-overview")
      .exists();
    assert
      .dom(".admin-feature-overview__status .d-pill")
      .hasText("2 problems need attention");
    assert
      .dom(".admin-feature-overview__numbers a.d-stat-tile__value")
      .hasAttribute("href", "/admin/features/advanced/problem-checks/problems");
  });

  test("an Overview tab with a page of its own shows the Overview", async function (assert) {
    pretender.get("/admin/feature-summaries/mcp-server.json", () =>
      response({ facts: [{ label: "Endpoint", value: "https://x/mcp" }] })
    );

    await visit("/admin/features/developers/mcp-server");

    assert.strictEqual(
      currentURL(),
      "/admin/features/developers/mcp-server/overview"
    );
    assert.dom(".admin-feature-overview__fact").includesText("https://x/mcp");
    assert.dom(".admin-feature-tab__page").doesNotExist();
  });

  test("a tab keeps its query params in its URL", async function (assert) {
    await visit("/admin/features/spaces/discussion/categories?type=support");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories?type=support"
    );

    await click(".admin-feature-item__tab[data-tab-id='posting'] a");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/posting"
    );

    await click(".admin-feature-item__tab[data-tab-id='categories'] a");

    assert.strictEqual(
      currentURL(),
      "/admin/features/spaces/discussion/categories?type=support",
      "coming back keeps the tab's filter"
    );
  });

  test("a feature's breadcrumbs name its section", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.dom(".d-breadcrumbs__item").exists({ count: 3 });
    assert
      .dom(".d-breadcrumbs__item:nth-child(2) a")
      .hasAttribute("href", "/admin/features/appearance");
  });

  test("feature pages register their trail once", async function (assert) {
    await visit("/admin/features/appearance/branding/fonts");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "Appearance", "Branding"]);

    await click(".admin-feature-item__tab[data-tab-id='logo'] a");

    assert.deepEqual(
      breadcrumbLabels(),
      ["Admin", "Appearance", "Branding"],
      "switching tabs keeps one trail"
    );

    await visit("/admin/features/appearance");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "Appearance"]);

    await visit("/admin/features");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "All features"]);
  });

  test("All settings, the one tab that opens a page of its own, keeps that page's trail", async function (assert) {
    pretender.get("/admin/site_settings.json", () =>
      response({ site_settings: [] })
    );

    await visit("/admin/all-settings");

    assert.deepEqual(breadcrumbLabels(), ["Admin", "All settings"]);
  });

  test("today's page with child routes leads with their feature's trail", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Community",
      "Moderation",
      i18n("admin.config.watched_words.title"),
    ]);

    await visit("/admin/customize/watched_words/action/censor");

    assert.deepEqual(
      breadcrumbLabels(),
      [
        "Admin",
        "Community",
        "Moderation",
        i18n("admin.config.watched_words.title"),
      ],
      "the trail stays once while the child route changes"
    );
  });

  test("core tabs open loaded routes", async function (assert) {
    await visit("/admin/features");
    const router = this.owner.lookup("service:router");

    const missing = adminIaMapSections().flatMap((section) =>
      section.items.flatMap((item) =>
        (item.tabs ?? [])
          .filter((tab) => tab.route)
          .filter((tab) => {
            try {
              router.urlFor(tab.route, ...(tab.routeModels ?? []));
              return false;
            } catch {
              return true;
            }
          })
          .map((tab) => `${item.id}/${tab.id}`)
      )
    );

    assert.deepEqual(missing, []);
    assert.dom(".admin-feature-card[data-feature-id='dashboard']").exists();
    assert.dom(".admin-feature-card[data-feature-id='reports']").exists();
  });

  test("an unknown feature goes back to All features", async function (assert) {
    await visit("/admin/features/appearance/nothing-here");

    assert.strictEqual(currentURL(), "/admin/features");
  });

  test("Debug shows a card for each tool outside the admin", async function (assert) {
    await visit("/admin/features/developers/debug");

    assert.strictEqual(currentURL(), "/admin/features/developers/debug/debug");
    assert
      .dom(".admin-feature-tab__page-embed .admin-feature-debug__error-logs a")
      .hasAttribute("href", "/logs");
    assert.dom(".admin-feature-tab__page").doesNotExist("no Manage button");
  });

  test("plugins can add a feature to a section", async function (assert) {
    addAdminFeature({
      section: "spaces",
      item: { id: "polls", name: "Polls", icon: "chart-bar" },
      tabs: [{ id: "settings", name: "Settings", settings: ["poll_enabled"] }],
    });

    await visit("/admin/features/spaces");
    await click(
      ".admin-feature-card[data-feature-id='polls'] .admin-feature-card__link"
    );

    assert.strictEqual(currentURL(), "/admin/features/spaces/polls/settings");
    assert.dom(".d-page-header__title").hasText("Polls");
  });
});

acceptance("Admin - features, new navigation on, moderator", function (needs) {
  needs.user({ admin: false, moderator: true });
  needs.settings({ admin_new_navigation: true });
  featureData(needs);

  test("shows only what moderators can use", async function (assert) {
    await visit("/admin/features/members");

    assert.dom(".admin-feature-card").exists({ count: 2 }, "Users and Groups");
    assert
      .dom(
        ".admin-feature-card[data-feature-id='users'] .admin-feature-card__link"
      )
      .hasAttribute(
        "href",
        "/admin/features/members/users",
        "the first tab lists users in place"
      );
  });

  test("admin-only features send moderators back", async function (assert) {
    await visit("/admin/features/appearance/branding");

    assert.strictEqual(currentURL(), "/admin/features");
  });

  test("pages under admin-only tabs send moderators back too", async function (assert) {
    await visit("/admin/features/site/tracking-and-seo/permalinks/new");

    assert.strictEqual(currentURL(), "/admin/features");
  });

  test("an Overview the server doesn't open to moderators isn't loaded", async function (assert) {
    let requested = false;
    pretender.get("/admin/feature-summaries/:id", () => {
      requested = true;
      return response({});
    });

    await visit("/admin/features/advanced/problem-checks/overview");

    assert.dom(".admin-feature-overview").doesNotExist();
    assert.false(requested);
  });

  test("today's pages lead with the trail through Moderation", async function (assert) {
    await visit("/admin/customize/watched_words/action/block");

    assert.deepEqual(breadcrumbLabels(), [
      "Admin",
      "Moderation",
      i18n("admin.config.watched_words.title"),
    ]);
  });
});

acceptance(
  "Admin - features, new navigation on, moderator with an Overview",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    needs.pretender((server, helper) => {
      server.get("/admin/features/registry.json", () =>
        helper.response({
          adminFeatures: {
            redirects: [],
            moderatorOverviews: ["problem-checks"],
          },
          adminTabSettings: {},
        })
      );
      server.get("/admin/feature-summaries/problem-checks.json", () =>
        helper.response({ status: { state: "on", label: "All clear" } })
      );
    });

    test("sees the Overview the server opens to moderators", async function (assert) {
      await visit("/admin/features/advanced/problem-checks/overview");

      assert.strictEqual(
        currentURL(),
        "/admin/features/advanced/problem-checks/overview"
      );
      assert.dom(".admin-feature-overview__status").hasText("All clear");
    });
  }
);

acceptance(
  "Admin - features, new navigation on, setup wizard",
  function (needs) {
    needs.user({
      admin: true,
      can_run_setup_wizard: false,
      can_run_design_wizard: true,
    });
    needs.settings({ admin_new_navigation: true });
    featureData(needs);

    test("Design wizard starts the wizard from its tab; Setup wizard waits for the wizard to be enabled", async function (assert) {
      await visit("/admin/features/appearance");
      await click(
        ".admin-feature-card[data-feature-id='setup-wizard'] .admin-feature-card__link"
      );

      assert.strictEqual(
        currentURL(),
        "/admin/features/appearance/setup-wizard/design-wizard"
      );
      assert
        .dom(".admin-feature-item__tab[data-tab-id='setup-wizard']")
        .doesNotExist("/wizard is off");
      assert
        .dom(
          ".admin-feature-tab__page-embed .admin-design-wizard-launch__button"
        )
        .exists();
    });
  }
);
