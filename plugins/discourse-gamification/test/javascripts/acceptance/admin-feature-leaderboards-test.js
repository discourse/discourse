import { currentURL, findAll, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const LEADERBOARDS = "/admin/plugins/discourse-gamification/leaderboards";

const LEADERBOARD = {
  id: 1,
  name: "All time",
  created_by_id: 1,
  default_period: 0,
  included_groups_ids: [],
  excluded_groups_ids: [],
  visible_to_groups_ids: [],
};

function stubPlugin(server, helper) {
  server.get("/admin/plugins/discourse-gamification.json", () =>
    helper.response({
      id: "discourse-gamification",
      name: "discourse-gamification",
      enabled: true,
      has_settings: true,
      humanized_name: "Gamification",
      is_discourse_owned: true,
      admin_route: {
        label: "gamification.admin.title",
        location: "discourse-gamification",
        use_new_show_route: true,
      },
      extras: {
        gamification_leaderboards: [LEADERBOARD],
        gamification_groups: [],
        gamification_recalculate_scores_remaining: 5,
      },
    })
  );
  server.get("/admin/config/site_settings.json", () =>
    helper.response({ site_settings: [] })
  );
  server.get("/admin/features/registry.json", () =>
    helper.response({
      adminFeatures: { redirects: [] },
      adminTabSettings: {},
    })
  );
}

// As config/admin_features.yml places it.
function addGamificationFeature() {
  addAdminFeature({
    section: "members",
    item: {
      id: "gamification",
      name: "Gamification",
      icon: "trophy",
      plugin: "discourse-gamification",
    },
    tabs: [
      {
        id: "leaderboards",
        name: i18n("gamification.leaderboard.title"),
        route: "adminPlugins.show.discourse-gamification-leaderboards",
        routeModels: ["discourse-gamification"],
        href: LEADERBOARDS,
        plugin: "discourse-gamification",
      },
      {
        id: "settings",
        name: "Settings",
        settings: ["discourse_gamification_enabled"],
      },
    ],
  });
}

acceptance("Gamification leaderboards, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({
    discourse_gamification_enabled: true,
    admin_new_navigation: true,
  });
  needs.pretender(stubPlugin);

  test("a page under the tab names the tab in its breadcrumbs", async function (assert) {
    addGamificationFeature();

    await visit(`${LEADERBOARDS}/new`);

    const crumbs = findAll(".d-breadcrumbs__link");
    assert.deepEqual(
      crumbs.slice(-2).map((crumb) => crumb.textContent.trim()),
      ["Gamification", i18n("gamification.leaderboard.title")]
    );
    assert
      .dom(crumbs.at(-1))
      .hasAttribute(
        "href",
        "/admin/features/members/gamification/leaderboards"
      );
  });

  test("leaving a page under the tab for another feature page", async function (assert) {
    addGamificationFeature();

    await visit(`${LEADERBOARDS}/new`);
    await visit("/admin/features");

    assert.strictEqual(currentURL(), "/admin/features");
    assert
      .dom(".d-breadcrumbs")
      .doesNotIncludeText(i18n("gamification.leaderboard.title"));
  });

  test("the list's button says Add", async function (assert) {
    addGamificationFeature();

    await visit(LEADERBOARDS);

    assert
      .dom(".leaderboard-admin__btn-new")
      .hasText(i18n("gamification.leaderboard.add"));
  });
});

acceptance("Gamification leaderboards, new navigation off", function (needs) {
  needs.user({ admin: true });
  needs.settings({ discourse_gamification_enabled: true });
  needs.pretender(stubPlugin);

  test("the list's button keeps today's text", async function (assert) {
    await visit(LEADERBOARDS);

    assert
      .dom(".leaderboard-admin__btn-new")
      .hasText(i18n("gamification.leaderboard.new"));
  });
});
