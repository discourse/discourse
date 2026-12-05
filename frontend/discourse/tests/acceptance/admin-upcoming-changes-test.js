import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

function buildChange(
  setting,
  status,
  impactType,
  impactRole,
  enabledFor,
  statusChangedAt = null
) {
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
      impact: `${impactType},${impactRole}`,
      impact_type: impactType,
      impact_role: impactRole,
      enabled_for: enabledFor,
      status_changed_at: statusChangedAt,
    },
  };
}

acceptance("Admin - Upcoming Changes - URL filters", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/config/upcoming-changes", () =>
      helper.response({
        upcoming_changes: [
          buildChange(
            "alpha_composer",
            "alpha",
            "other",
            "moderators",
            "no_one"
          ),
          buildChange(
            "beta_sidebar",
            "beta",
            "feature",
            "all_members",
            "everyone"
          ),
          buildChange(
            "stable_defaults",
            "stable",
            "site_setting_default",
            "staff",
            "everyone"
          ),
        ],
      })
    );
    server.put("/admin/config/upcoming-changes/toggle", () =>
      helper.response({ success: "OK" })
    );
  });

  test("filters by the updated state after a toggle", async function (assert) {
    await visit("/admin/config/upcoming-changes");
    await click(
      ".upcoming-change-row[data-upcoming-change='beta_sidebar'] .upcoming-change__enabled"
    );
    await fillIn(".d-filter-controls__dropdown--enabled", "enabled");

    assert
      .dom(".upcoming-change-row[data-upcoming-change='beta_sidebar']")
      .doesNotExist();
  });

  test("preserves the legacy changeNamesFilter parameter", async function (assert) {
    await visit(
      "/admin/config/upcoming-changes?changeNamesFilter=alpha_composer,beta_sidebar"
    );

    assert
      .dom(".d-filter-controls__input")
      .hasValue("alpha_composer,beta_sidebar");
    assert.dom(".upcoming-change-row").exists({ count: 2 });

    await fillIn(".d-filter-controls__input", "beta_sidebar");
    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?changeNamesFilter=beta_sidebar"
    );
  });

  test("re-seeds filters on a same-route transition", async function (assert) {
    await visit(
      "/admin/config/upcoming-changes?changeNamesFilter=alpha_composer"
    );
    await visit("/admin/config/upcoming-changes?status=stable");

    assert.dom(".d-filter-controls__input").hasValue("");
    assert.dom(".d-filter-controls__dropdown--status").hasValue("stable");
    assert
      .dom(".upcoming-change-row[data-upcoming-change='stable_defaults']")
      .exists();
  });

  test("reset removes every owned parameter", async function (assert) {
    await visit(
      "/admin/config/upcoming-changes?changeNamesFilter=beta&status=beta&type=feature&impactRole=all_members&enabled=enabled"
    );

    assert.dom(".upcoming-change-row").exists({ count: 1 });
    await click(".d-filter-controls__reset");

    assert.strictEqual(currentURL(), "/admin/config/upcoming-changes");
    assert.dom(".d-filter-controls__input").hasValue("");
    assert.dom(".d-filter-controls__dropdown--status").hasValue("all");
    assert.dom(".upcoming-change-row").exists({ count: 3 });
  });
});

/** Changes whose status dates and names sort differently. */
function sortingChanges() {
  return [
    buildChange(
      "beta_old",
      "beta",
      "feature",
      "all_members",
      "no_one",
      "2026-01-01T00:00:00Z"
    ),
    buildChange(
      "alpha_recent",
      "alpha",
      "feature",
      "all_members",
      "no_one",
      "2026-06-01T00:00:00Z"
    ),
    buildChange(
      "experimental_untracked",
      "experimental",
      "feature",
      "all_members",
      "no_one"
    ),
    buildChange(
      "stable_middle",
      "stable",
      "feature",
      "all_members",
      "everyone",
      "2026-03-01T00:00:00Z"
    ),
  ];
}

acceptance("Admin - Upcoming Changes - Site settings", function (needs) {
  needs.user();
  needs.settings({ mobile_footer_navigation: false });

  needs.pretender((server, helper) => {
    let enabled = false;
    server.get("/admin/site_settings", () =>
      helper.response({
        site_settings: [
          {
            setting: "mobile_footer_navigation_tabs",
            humanized_name: "Mobile footer navigation tabs",
            description: "Choose which tabs to display.",
            default: "*",
            value: "*",
            category: "required",
            type: "string",
            depends_on: ["mobile_footer_navigation"],
            depends_on_humanized_names: ["Mobile footer navigation"],
            depends_on_values: { mobile_footer_navigation: [true] },
            depends_on_upcoming_change_values: {
              mobile_footer_navigation: enabled,
            },
            depends_behavior: "hidden",
          },
        ],
      })
    );
    server.get("/admin/config/upcoming-changes", () =>
      helper.response({
        upcoming_changes: [
          buildChange(
            "mobile_footer_navigation",
            "experimental",
            "feature",
            "all_members",
            enabled ? "everyone" : "no_one"
          ),
        ],
      })
    );
    server.put("/admin/config/upcoming-changes/toggle", (request) => {
      enabled = JSON.parse(request.requestBody).enabled;
      return helper.response({ success: "OK" });
    });
  });

  test("refreshes dependent site settings after toggling a rollout", async function (assert) {
    const settingsPath = "/admin/site_settings";
    const upcomingChangesPath = "/admin/config/upcoming-changes";
    const setting = '[data-setting="mobile_footer_navigation_tabs"]';
    const toggle =
      ".upcoming-change-row[data-upcoming-change='mobile_footer_navigation'] .upcoming-change__enabled";

    await visit(settingsPath);
    assert.dom(setting).doesNotExist("the setting starts hidden");

    await visit(upcomingChangesPath);
    await click(toggle);
    await visit(settingsPath);
    assert.dom(setting).exists("enabling the rollout reveals the setting");

    await visit(upcomingChangesPath);
    await click(toggle);
    await visit(settingsPath);
    assert.dom(setting).doesNotExist("disabling the rollout hides the setting");
  });
});

acceptance("Admin - Upcoming Changes - Sorting", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/config/upcoming-changes", () =>
      helper.response({
        upcoming_changes: sortingChanges(),
      })
    );
  });

  async function chooseSort(value) {
    await click(".d-filter-controls__sort-trigger");
    await click(`.d-filter-controls__sort-option[data-sort='${value}']`);
  }

  function rowOrder() {
    return [...document.querySelectorAll(".upcoming-change-row")].map(
      (row) => row.dataset.upcomingChange
    );
  }

  test("sorts by most recent status change by default", async function (assert) {
    await visit("/admin/config/upcoming-changes");

    assert.dom(".d-filter-controls__sort-trigger").hasText("Recently updated");
    assert.deepEqual(rowOrder(), [
      "experimental_untracked",
      "alpha_recent",
      "stable_middle",
      "beta_old",
    ]);
  });

  test("sorts by status and name, keeping the choice in the URL", async function (assert) {
    await visit("/admin/config/upcoming-changes");

    await chooseSort("status");
    assert
      .dom(".d-filter-controls__sort-trigger")
      .hasAttribute("aria-label", "Sort by: Status");
    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?sort=status"
    );
    assert.deepEqual(rowOrder(), [
      "stable_middle",
      "beta_old",
      "alpha_recent",
      "experimental_untracked",
    ]);

    await chooseSort("name");
    assert.deepEqual(rowOrder(), [
      "alpha_recent",
      "beta_old",
      "experimental_untracked",
      "stable_middle",
    ]);

    await chooseSort("recently_updated");
    assert.strictEqual(currentURL(), "/admin/config/upcoming-changes");
  });

  test("keeps the sort when filters are reset", async function (assert) {
    await visit("/admin/config/upcoming-changes?sort=status&status=beta");

    assert.deepEqual(rowOrder(), ["beta_old"]);
    await click(".d-filter-controls__reset");

    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?sort=status"
    );
    assert.dom(".d-filter-controls__sort-trigger").hasText("Status");
    assert.strictEqual(rowOrder()[0], "stable_middle");
  });

  test("keeps filters from the URL when the sort changes", async function (assert) {
    await visit("/admin/config/upcoming-changes?status=beta");

    await chooseSort("name");

    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?status=beta&sort=name"
    );
    assert.dom(".d-filter-controls__dropdown--status").hasValue("beta");
    assert.deepEqual(rowOrder(), ["beta_old"]);
  });

  test("keeps selected filters when the sort changes", async function (assert) {
    await visit("/admin/config/upcoming-changes");
    await fillIn(".d-filter-controls__dropdown--status", "beta");

    await chooseSort("name");

    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?status=beta&sort=name"
    );
    assert.dom(".d-filter-controls__dropdown--status").hasValue("beta");
    assert.deepEqual(rowOrder(), ["beta_old"]);
  });

  test("keeps the sort when a filter changes", async function (assert) {
    await visit("/admin/config/upcoming-changes?sort=name");

    await fillIn(".d-filter-controls__dropdown--status", "beta");

    assert.strictEqual(
      currentURL(),
      "/admin/config/upcoming-changes?sort=name&status=beta"
    );
    assert.dom(".d-filter-controls__sort-trigger").hasText("Name");
  });
});

acceptance(
  "Admin - Upcoming Changes - Sorting with new select controls",
  function (needs) {
    needs.user();
    needs.settings({ enable_new_select_controls: true });

    needs.pretender((server, helper) => {
      server.get("/admin/config/upcoming-changes", () =>
        helper.response({ upcoming_changes: sortingChanges() })
      );
    });

    const SORT = ".d-filter-controls__sort";

    function rowOrder() {
      return [...document.querySelectorAll(".upcoming-change-row")].map(
        (row) => row.dataset.upcomingChange
      );
    }

    test("sorts by status, keeping the choice in the URL", async function (assert) {
      await visit("/admin/config/upcoming-changes");

      assert.dSelect(SORT).hasValue("recently_updated");

      await dSelect(SORT).select("status");

      assert.dSelect(SORT).hasLabel("Status");
      assert.strictEqual(
        currentURL(),
        "/admin/config/upcoming-changes?sort=status"
      );
      assert.deepEqual(rowOrder(), [
        "stable_middle",
        "beta_old",
        "alpha_recent",
        "experimental_untracked",
      ]);

      await dSelect(SORT).select("recently_updated");

      assert.strictEqual(currentURL(), "/admin/config/upcoming-changes");
    });

    test("takes the sort from the URL and keeps it when filters are reset", async function (assert) {
      await visit("/admin/config/upcoming-changes?sort=status&status=beta");

      assert.dSelect(SORT).hasValue("status");

      await click(".d-filter-controls__reset");

      assert.strictEqual(
        currentURL(),
        "/admin/config/upcoming-changes?sort=status"
      );
      assert.dSelect(SORT).hasValue("status");
      assert.strictEqual(rowOrder()[0], "stable_middle");
    });
  }
);
