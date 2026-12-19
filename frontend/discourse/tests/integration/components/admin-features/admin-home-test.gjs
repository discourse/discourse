import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHome from "discourse/admin/components/admin-home";
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { withPluginApi } from "discourse/lib/plugin-api";
import { setupPluginFeatures } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

const sectionOf = (itemId) =>
  adminIaSections().find((s) =>
    s.items.some((i) => i.id === itemId && !i.shortcut)
  ).id;

module("Integration | Component | AdminHome", function (hooks) {
  setupRenderingTest(hooks);
  setupPluginFeatures(hooks);

  hooks.beforeEach(function () {
    pretender.get("/admin/config/site_settings.json", () =>
      response({ site_settings: [] })
    );
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [] })
    );
  });

  test("shows search, Explore, Recent changes, Updates and Support in order", async function (assert) {
    await render(<template><AdminHome /></template>);

    const blocks = [
      ".admin-home__search",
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
      [0, 1, 2, 3, 4]
    );
  });

  test("Explore shows the server's suggestions first", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [{ kind: "setup_wizard" }] })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom("[data-group='explore'] .admin-feature-tile")
      .includesText(i18n("admin.new_navigation.explore.setup_wizard.title"));
  });

  test("Explore still suggests new features when suggestions fail", async function (assert) {
    pretender.get("/admin/features/explore.json", () => response(500, {}));

    await render(<template><AdminHome /></template>);

    assert.dom("[data-group='explore'] .admin-feature-tile").exists();
  });

  test("lists the latest setting changes, linking to all of them", async function (assert) {
    pretender.get("/admin/logs/staff_action_logs.json", ({ queryParams }) => {
      assert.strictEqual(queryParams.action_name, "change_site_setting");
      assert.strictEqual(queryParams.limit, "5");
      return response({
        staff_action_logs: [
          {
            id: 7,
            subject: "title",
            new_value: "New title",
            acting_user: { username: "sam" },
            created_at: "2026-12-16T10:00:00Z",
          },
        ],
      });
    });

    pretender.get("/admin/config/site_settings.json", ({ queryParams }) =>
      response({
        site_settings: [
          queryParams["filter_names[]"] ?? queryParams.filter_names,
        ]
          .flat()
          .map((setting) => ({ setting, humanized_name: "Site title" })),
      })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__recent-changes [data-change-id='7']")
      .includesText("Site title")
      .includesText("New title")
      .includesText("sam");
    assert
      .dom(
        ".admin-home__recent-changes [data-change-id='7'] .admin-home__list-title"
      )
      .hasAttribute("title", "title", "keeps the key at hand");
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
    assert.dom(".admin-home__recent-changes").exists();
  });

  test("passes the version check to the update notice outlet", async function (assert) {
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
    pretender.get("/admin/features/explore.json", () =>
      response({ suggestions: [], version: { latest_version: "2026.12.0" } })
    );

    await render(<template><AdminHome /></template>);

    assert.dom(".admin-home__updates .test-update-notice").hasText("2026.12.0");
  });

  test("Support links to community support without hosted support", async function (assert) {
    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__support-link")
      .hasAttribute("href", "https://meta.discourse.org")
      .hasText(i18n("admin.new_navigation.home.support_community"));
  });

  test("Support links to the Support feature once it has tabs", async function (assert) {
    withPluginApi((api) =>
      api.addAdminFeatureTab({
        section: ADMIN_IA_SECTIONS.find((s) =>
          s.items.some((i) => i.id === "support")
        ).id,
        item: "support",
        tab: { id: "tickets", name: "Tickets", settings: ["title"] },
      })
    );

    await render(<template><AdminHome /></template>);

    assert
      .dom(".admin-home__support-link")
      .hasAttribute("href", `/admin/features/${sectionOf("support")}/support`);
  });
});
