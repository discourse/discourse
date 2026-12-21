import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { resetAdminFeatures } from "discourse/admin/lib/admin-ia-plugin-features";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { adminIaMapSections } from "discourse/admin/lib/admin-ia-sections";
import { withPluginApi } from "discourse/lib/plugin-api";
import {
  addAdminFeature,
  addAdminFeatureTab,
} from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const DAY = 24 * 60 * 60 * 1000;
const visit = (url, daysAgo) => ({
  url,
  title: url,
  icon: "gear",
  at: Date.now() - daysAgo * DAY,
});

const asModerator = (owner) =>
  owner
    .lookup("service:current-user")
    .setProperties({ admin: false, moderator: true, staff: true });

const sectionOf = (itemId) =>
  adminIaSections().find((s) =>
    s.items.some((i) => i.id === itemId && !i.shortcut)
  ).id;

const tileTitles = (group) =>
  [
    ...document.querySelectorAll(
      `[data-group='${group}'] .admin-feature-tile__title`
    ),
  ].map((title) => title.textContent.trim());

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: true, moderator: false, staff: true });
    this.owner.lookup("service:admin-features-history").load = async () => {};
  });

  hooks.afterEach(() => resetAdminFeatures());

  test("shows search, Recent, Explore, Recent changes, Updates and Support in order", async function (assert) {
    this.owner.lookup("service:admin-features-history").visits = [
      visit("/admin/features/appearance", 1),
    ];
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );
    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
      "[data-group='recent']",
      "[data-group='explore']",
      ".admin-home__recent-changes",
      ".admin-home__updates",
      ".admin-home__support",
    ];
    const rendered = [...document.querySelectorAll(blocks.join(","))];

    assert.deepEqual(
      rendered.map((el) =>
        blocks.findIndex((selector) => el.matches(selector))
      ),
      [0, 1, 2, 3, 4, 5]
    );
  });

  test("Recent ranks pages as History does, linking to History", async function (assert) {
    this.owner.lookup("service:admin-features-history").visits = [
      visit("/admin/once", 1),
      visit("/admin/often", 3),
      visit("/admin/often", 2),
      visit("/admin", 0),
      visit("/admin/old", 40),
    ];
    await render(<template><AdminHome /></template>);

    assert.deepEqual(
      tileTitles("recent"),
      ["/admin/often", "/admin/once"],
      "leaves out Home and pages not visited this month"
    );
    assert
      .dom("[data-group='recent'] .admin-home__view-all")
      .hasAttribute("href", "/admin/history");
  });

  test("Recent shows the six pages used most", async function (assert) {
    this.owner.lookup("service:admin-features-history").visits = [
      1, 2, 3, 4, 5, 6, 7,
    ].map((n) => visit(`/admin/page-${n}`, n));
    await render(<template><AdminHome /></template>);

    assert.strictEqual(tileTitles("recent").length, 6);
  });

  test("Recent stays out of the way without visits", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='recent']").doesNotExist();
  });

  test("Explore shows the server's suggestions first", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({
        suggestions: [
          { kind: "setup_wizard" },
          { kind: "searches_without_results", terms: ["kittens"] },
          { kind: "feature_off", setting: "enable_badges" },
          { kind: "unknown" },
        ],
      })
    );
    addAdminFeature({
      section: "appearance",
      item: { id: "shiny", name: "Shiny", isNew: true },
      tabs: [{ id: "one", settings: ["title"] }],
    });

    await render(<template><AdminHome /></template>);

    assert.deepEqual(tileTitles("explore"), [
      i18n("admin.new_navigation.explore.setup_wizard.title"),
      i18n("admin.new_navigation.explore.searches_without_results.title"),
      i18n("admin.new_navigation.explore.feature_off.title", {
        name: adminIaSections()
          .flatMap((s) => s.items)
          .find((i) => i.id === "badges").name,
      }),
      "Shiny",
    ]);
  });

  test("Explore leaves out new features already opened", async function (assert) {
    addAdminFeature({
      section: "appearance",
      item: { id: "shiny", name: "Shiny", isNew: true },
      tabs: [{ id: "one", settings: ["title"] }],
    });
    this.owner.lookup("service:admin-features-history").visits = [
      visit("/admin/features/appearance/shiny", 1),
    ];

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='explore']").doesNotExist();
  });

  test("Explore still suggests new features when suggestions fail", async function (assert) {
    pretender.get("/admin/features/explore.json", () => response(500, {}));
    addAdminFeature({
      section: "appearance",
      item: { id: "shiny", name: "Shiny", isNew: true },
      tabs: [{ id: "one", settings: ["title"] }],
    });

    await render(<template><AdminHome /></template>);

    assert.deepEqual(tileTitles("explore"), ["Shiny"]);
  });

  test("moderators' Explore suggests only features they can use", async function (assert) {
    asModerator(this.owner);
    addAdminFeature({
      section: "appearance",
      item: { id: "admins-only", name: "Admins only", isNew: true },
      tabs: [{ id: "one", settings: ["title"] }],
    });
    addAdminFeature({
      section: "analytics",
      item: { id: "insights", name: "Insights", isNew: true },
      tabs: [{ id: "one", route: "adminReports", moderator: true }],
    });

    await render(<template><AdminHome /></template>);

    assert.deepEqual(tileTitles("explore"), ["Insights"]);
  });

  test("moderators' Updates links to the Updates they can open", async function (assert) {
    asModerator(this.owner);

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__updates .admin-home__view-all")
      .hasAttribute("href", `/admin/features/${sectionOf("updates")}/updates`);
  });

  test("lists the latest setting changes by name and place, linking to all of them", async function (assert) {
    addAdminFeature({
      section: "appearance",
      item: { id: "shiny", name: "Shiny" },
      tabs: [
        { id: "looks", name: "Looks", settings: ["shiny_title"] },
        { id: "other", name: "Other", settings: ["logo"] },
      ],
    });
    pretender.get("/admin/logs/staff_action_logs.json", ({ queryParams }) => {
      assert.step(`${queryParams.action_name} ${queryParams.limit}`);
      return response({
        staff_action_logs: [
          {
            id: 7,
            subject: "shiny_title",
            new_value: "New title",
            acting_user: { username: "sam" },
            created_at: "2026-12-16T10:00:00Z",
          },
        ],
      });
    });
    pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
      assert.step(
        `names ${[queryParams["filter_names[]"] ?? queryParams.filter_names].flat()}`
      );
      return response({
        site_settings: [
          { setting: "shiny_title", humanized_name: "Site title" },
        ],
      });
    });

    await render(<template><AdminHome /></template>);

    assert.verifySteps(["change_site_setting 5", "names shiny_title"]);
    assert
      .dom(
        ".admin-home__recent-changes [data-change-id='7'] .admin-home__list-title"
      )
      .hasText("Site title New title")
      .hasAttribute("title", "shiny_title", "keeps the key at hand");
    assert
      .dom(
        ".admin-home__recent-changes [data-change-id='7'] .admin-home__list-meta"
      )
      .includesText("Shiny › Looks · sam");
    assert
      .dom(".admin-home__recent-changes .admin-home__view-all")
      .hasAttribute("href", "/admin/recent-changes");
  });

  test("Recent changes is empty when the log can't load", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", () =>
      response(500, {})
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__recent-changes .admin-home__list-empty")
      .hasText(i18n("admin.new_navigation.home.recent_changes_empty"));
    assert.dom(".admin-home__updates").exists();
  });

  test("moderators get no setting changes, which they can't see", async function (assert) {
    asModerator(this.owner);
    pretender.get("/admin/logs/staff_action_logs.json", () => {
      assert.step("staff action logs");
      return response({ staff_action_logs: [] });
    });

    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__recent-changes").doesNotExist();
    assert.dom(".admin-home__updates").exists();
    assert.verifySteps([]);
  });

  test("lists the newest updates, linking to Updates", async function (assert) {
    pretender.get("/admin/whats-new.json", () =>
      response({
        new_features: [
          { id: 1, title: "Older", created_at: "2026-10-01T00:00:00Z" },
          { id: 2, title: "Newer", created_at: "2026-12-01T00:00:00Z" },
        ],
      })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__updates .admin-home__list-title")
      .exists({ count: 2 })
      .hasText("Newer");
    assert
      .dom(".admin-home__updates .admin-home__view-all")
      .hasAttribute("href", `/admin/features/${sectionOf("updates")}/updates`);
  });

  test("Updates is empty when What's new can't load", async function (assert) {
    pretender.get("/admin/whats-new.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__updates .admin-home__list-empty")
      .hasText(i18n("admin.new_navigation.home.updates_empty"));
  });

  test("says whether the site is up to date and passes the version check to the update notice outlet", async function (assert) {
    withPluginApi((api) =>
      api.renderInOutlet(
        "admin-upgrade-header",
        <template>
          <span class="test-update-notice">
            {{@outletArgs.versionCheck.latest_version}}
          </span>
        </template>
      )
    );
    pretender.get("/admin/version_check.json", () =>
      response({
        installed_version: "2026.11.0",
        latest_version: "2026.12.0",
        missing_versions_count: 1,
        updated_at: "2026-12-18T10:00:00Z",
      })
    );

    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__updates .test-update-notice").hasText("2026.12.0");
    assert.dom(".admin-home__version.--warning").hasText(
      i18n("admin.dashboard.sections.system.update_available", {
        version: "2026.12.0",
      })
    );
  });

  test("Support links to community support without hosted support", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__support-link")
      .hasAttribute("href", "https://meta.discourse.org")
      .hasText(i18n("admin.new_navigation.home.support_community"));
  });

  test("Support links to the Support feature once it has tabs", async function (assert) {
    addAdminFeatureTab({
      section: adminIaMapSections().find((s) =>
        s.items.some((i) => i.id === "support")
      ).id,
      item: "support",
      tab: { id: "tickets", name: "Tickets", settings: ["title"] },
    });

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__support-link")
      .hasAttribute("href", `/admin/features/${sectionOf("support")}/support`);
  });

  test("search opens the command center's admin scope", async function (assert) {
    this.owner.lookup("service:site-settings").enable_command_center = true;
    this.owner.lookup("service:command-center").open = (options) =>
      assert.step(`open ${options.scope}`);

    await render(<template><AdminHome /></template>);
    await click(".admin-home__search");

    assert.verifySteps(["open admin"]);
  });
});
