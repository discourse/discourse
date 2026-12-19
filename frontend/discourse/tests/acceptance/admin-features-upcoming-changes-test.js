import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/site/updates/upcoming-changes";

function buildChange(setting, status, enabledFor) {
  return {
    setting,
    humanized_name: setting,
    description: setting,
    plugin: null,
    value: enabledFor === "everyone",
    dependents: [],
    overriding_defaults: false,
    groups: "",
    upcoming_change: {
      status,
      impact: "feature,all_members",
      impact_type: "feature",
      impact_role: "all_members",
      enabled_for: enabledFor,
      status_changed_at: null,
    },
  };
}

function upcomingChanges(needs, state) {
  needs.hooks.beforeEach(() => {
    state.changes = [
      buildChange("alpha_composer", "alpha", "no_one"),
      buildChange("beta_sidebar", "beta", "everyone"),
    ];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/config/upcoming-changes", () =>
      helper.response({ upcoming_changes: state.changes })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { features: [], tabs: [], redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance(
  "Admin - Upcoming changes feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    upcomingChanges(needs, {});

    test("today's upcoming changes page stays", async function (assert) {
      await visit("/admin/config/upcoming-changes?changeNamesFilter=beta");

      assert.strictEqual(
        currentURL(),
        "/admin/config/upcoming-changes?changeNamesFilter=beta"
      );
      assert.dom(".upcoming-change-row").exists({ count: 1 });
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Upcoming changes feature, new navigation on",
  function (needs) {
    const state = {};

    needs.user({ admin: true, has_new_upcoming_changes: true });
    needs.settings({ admin_new_navigation: true });
    upcomingChanges(needs, state);

    test("the Upcoming changes tab lists them in place, filters in its URL", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='upcoming-changes'] .upcoming-change-row"
        )
        .exists({ count: 2 });
      assert.false(
        this.container.lookup("service:current-user").has_new_upcoming_changes,
        "marks the changes seen"
      );

      await fillIn(".d-filter-controls__input", "beta_sidebar");

      assert.strictEqual(currentURL(), `${TAB}?changeNamesFilter=beta_sidebar`);
      assert.dom(".upcoming-change-row").exists({ count: 1 });

      await fillIn(".d-filter-controls__dropdown--status", "alpha");

      assert.true(currentURL().includes("status=alpha"));

      await click(".d-filter-controls__reset");

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".upcoming-change-row").exists({ count: 2 });
    });

    test("a link with today's filters opens the tab filtered", async function (assert) {
      await visit(`${TAB}?changeNamesFilter=alpha_composer&status=alpha`);

      assert.dom(".d-filter-controls__input").hasValue("alpha_composer");
      assert.dom(".d-filter-controls__dropdown--status").hasValue("alpha");
      assert
        .dom(".upcoming-change-row[data-upcoming-change='alpha_composer']")
        .exists();
      assert.dom(".upcoming-change-row").exists({ count: 1 });
    });

    test("with no changes it says so", async function (assert) {
      state.changes = [];

      await visit(TAB);

      assert.dom(".admin-feature-tab .admin-config-area-empty-list").exists();
    });

    test("today's upcoming changes URL opens the tab, keeping the filter", async function (assert) {
      await visit(
        "/admin/config/upcoming-changes?changeNamesFilter=beta_sidebar"
      );

      assert.strictEqual(currentURL(), `${TAB}?changeNamesFilter=beta_sidebar`);
      assert.dom(".d-filter-controls__input").hasValue("beta_sidebar");
      assert.dom(".admin-feature-tab .upcoming-change-row").exists({
        count: 1,
      });
    });
  }
);
