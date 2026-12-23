import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import reportsBulkFixtures from "discourse/tests/fixtures/reports-bulk";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

acceptance("Reports", function (needs) {
  needs.user();

  test("Visit reports page", async function (assert) {
    await visit("/admin/reports");

    assert.dom(".admin-reports-list__row").exists({ count: 1 });
    assert.dom(".admin-list__name").hasText("My report");
    assert.dom(".admin-list__about").hasText("List of my activities");
    assert
      .dom(".admin-reports-list__group")
      .hasText(i18n("admin.reports.group_other"), "the group is a tag");
  });

  test("Visit report page", async function (assert) {
    await visit("/admin/features/reports/reports/admin_logins");

    assert.dom(".export-csv-btn").exists();
  });

  // parity: reports.show.back-to-all-reports
  test("leads back to all reports through the breadcrumbs when opened directly", async function (assert) {
    await visit("/admin/features/reports/reports/admin_logins");

    assert.dom(".back-button").doesNotExist();
    assert
      .dom(".d-breadcrumbs__item a[href^='/admin/features/reports']")
      .exists();
  });

  // parity: reports.back-to-dashboard
  test("goes back to the Dashboard tab when opened from it", async function (assert) {
    await visit("/admin/features/dashboard/highlights");
    await visit("/admin/features/reports/reports/admin_logins");

    assert
      .dom(".back-button")
      .hasAttribute("href", "/admin/features/dashboard/highlights")
      .includesText(i18n("admin.reports.back_to_dashboard"));
  });
});

acceptance("Reports | Moderator related items", function (needs) {
  needs.user({ admin: false, moderator: true });

  let requestParams;
  needs.hooks.beforeEach(() => (requestParams = undefined));

  needs.pretender((server, helper) => {
    server.get("/admin/reports/bulk", (request) => {
      if (
        Object.keys(request.queryParams).some((key) =>
          key.startsWith("reports[signups]")
        )
      ) {
        requestParams = request.queryParams;
      }
      return helper.response(reportsBulkFixtures["/admin/reports/bulk"]);
    });
  });

  test("moderators request only report aggregates", async function (assert) {
    await visit("/admin/features/reports/reports/signups");

    assert.strictEqual(
      requestParams["reports[signups][include_related_items]"],
      undefined,
      "omits the identity-level payload"
    );
    assert.dom(".admin-report.signups").exists("shows the aggregate report");
  });

  // parity: reports.back-to-dashboard
  test("goes back to the dashboard when opened from it", async function (assert) {
    await visit("/admin/features/dashboard/highlights");
    await visit("/admin/features/reports/reports/admin_logins");

    assert
      .dom(".back-button")
      .hasAttribute("href", "/admin/features/dashboard/highlights")
      .includesText(i18n("admin.reports.back_to_dashboard"));
  });

  test("has no way back to Home, which isn't a dashboard", async function (assert) {
    await visit("/admin");
    await visit("/admin/features/reports/reports/admin_logins");

    assert.dom(".back-button").doesNotExist();
  });
});

acceptance("Reports | Plugin groups sorted by display name", function (needs) {
  needs.user();
  needs.pretender((server, helper) => {
    server.get("/admin/reports", () => {
      return helper.response({
        reports: [
          {
            title: "Zebra Report",
            description: "From zebra plugin",
            type: "zebra_report",
            plugin: "zebra-plugin",
            plugin_display_name: "Zebra Analytics",
          },
          {
            title: "Alpha Report",
            description: "From alpha plugin",
            type: "alpha_report",
            plugin: "alpha-plugin",
            plugin_display_name: "Alpha Metrics",
          },
          {
            title: "Middle Report",
            description: "From middle plugin",
            type: "middle_report",
            plugin: "middle-plugin",
            plugin_display_name: "Middle Stats",
          },
        ],
      });
    });
  });

  // parity: sidebar.reports.links
  test("the Reports tab's filter resets when coming back and ignores case", async function (assert) {
    const items = ".admin-reports-list__row";
    await visit("/admin/features/reports/reports");
    assert.dom(items).exists({ count: 3 });

    await fillIn(".d-filter-controls__input", "zebra");
    assert.dom(items).exists({ count: 1 });

    await visit("/admin");
    await visit("/admin/features/reports/reports");
    assert.dom(items).exists({ count: 3 }, "coming back resets the filter");

    await fillIn(".d-filter-controls__input", "ALPHA");
    assert.dom(items).exists({ count: 1 }, "the filter ignores case");
  });

  test("plugin report groups are sorted alphabetically by display name", async function (assert) {
    await visit("/admin/reports");

    const groups = [
      ...document.querySelectorAll(".d-filter-controls__dropdown option"),
    ].map((el) => el.textContent.trim());

    assert.deepEqual(groups, [
      i18n("admin.reports.all_groups"),
      "Alpha Metrics",
      "Middle Stats",
      "Zebra Analytics",
    ]);
  });
});

acceptance("Reports | Filter query params", function (needs) {
  needs.user();

  needs.pretender((server, helper) => {
    server.get("/admin/reports", () => {
      return helper.response({
        reports: [
          {
            title: "Signups",
            description: "New account creations",
            type: "signups",
          },
          {
            title: "Topics",
            description: "New topics of all statuses",
            type: "topics",
          },
          {
            title: "Flags",
            description: "Number of flags created",
            type: "flags",
          },
        ],
      });
    });
  });

  test("typing in the filter box reflects the search in the URL", async function (assert) {
    await visit("/admin/reports");

    await fillIn(".d-filter-controls__input", "signups");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?filter=signups",
      "writes the text filter to the URL"
    );
    assert.dom(".admin-reports-list__row").exists({ count: 1 });
    assert
      .dom(".admin-list__name")
      .hasText("Signups", "only shows the matching report");
    assert
      .dom(".d-filter-controls__input")
      .isFocused("keeps focus while the URL updates");

    await fillIn(".d-filter-controls__input", "");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports",
      "clearing the search removes the param"
    );
    assert.dom(".admin-reports-list__row").exists({ count: 3 });
  });

  test("selecting a group reflects it in the URL", async function (assert) {
    await visit("/admin/reports");

    await select(".d-filter-controls__dropdown", "moderation_and_security");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?group=moderation_and_security",
      "writes the group to the URL"
    );
    assert.dom(".admin-reports-list__group").exists({ count: 1 });
    assert.dom(".admin-reports-list__row").exists({ count: 1 });

    await select(".d-filter-controls__dropdown", "all");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports",
      "selecting all groups removes the param"
    );
    assert.dom(".admin-reports-list__group").exists({ count: 3 });
  });

  test("picks a group from a typeahead with the new select controls", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    await visit("/admin/reports");

    assert.dom(".d-filter-controls__dropdown").hasClass("--typeahead");

    await dSelect(".d-filter-controls__dropdown").select(
      "moderation_and_security"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?group=moderation_and_security"
    );
  });

  test("pre-selects the group from the URL", async function (assert) {
    await visit("/admin/reports?group=content");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?group=content"
    );
    assert.dom(".d-filter-controls__dropdown").hasValue("content");
    assert.dom(".admin-reports-list__group").exists({ count: 1 });
    assert
      .dom(".admin-list__name")
      .hasText("Topics", "only shows reports from the group in the URL");
  });

  test("re-derives the group when the URL changes without leaving the route", async function (assert) {
    // e.g. clicking a link that carries a different ?group= while already on
    // the page; removing the params entirely is not covered because a
    // same-route transition to the bare URL fires no route event at all
    await visit("/admin/reports?group=content");

    assert.dom(".d-filter-controls__dropdown").hasValue("content");

    await visit("/admin/reports?group=moderation_and_security");

    assert
      .dom(".d-filter-controls__dropdown")
      .hasValue(
        "moderation_and_security",
        "re-selects the dropdown from the new URL"
      );
    assert
      .dom(".admin-list__name")
      .hasText("Flags", "re-filters to the new group");
  });

  test("a report's group tag filters the list to that group", async function (assert) {
    await visit("/admin/reports");
    await click(
      ".admin-reports-list__row[data-item-id='topics'] .admin-reports-list__group"
    );

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?group=content"
    );
    assert.dom(".d-filter-controls__dropdown").hasValue("content");
    assert.dom(".admin-reports-list__row").exists({ count: 1 });
  });

  test("falls back to all groups when the URL group is unknown", async function (assert) {
    await visit("/admin/reports?group=nonsense");

    assert.dom(".d-filter-controls__dropdown").hasValue("all");
    assert.dom(".admin-reports-list__group").exists({ count: 3 });
    assert.dom(".admin-reports-list__row").exists({ count: 3 });
  });

  test("reset button clears both params from the URL", async function (assert) {
    await visit("/admin/reports");

    await fillIn(".d-filter-controls__input", "signups");
    await select(".d-filter-controls__dropdown", "engagement");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports?filter=signups&group=engagement",
      "both filters are in the URL"
    );

    await click(".d-filter-controls__reset");

    assert.strictEqual(
      currentURL(),
      "/admin/features/reports/reports",
      "clears both params in one write"
    );
    assert.dom(".d-filter-controls__input").hasValue("");
    assert.dom(".d-filter-controls__dropdown").hasValue("all");
    assert.dom(".admin-reports-list__row").exists({ count: 3 });
  });
});

acceptance("Reports: filters", function (needs) {
  needs.user();
  needs.site({
    groups: [
      {
        id: 88,
        name: "tl1",
      },
      {
        id: 89,
        name: "tl2",
      },
    ],
  });

  test("sets the group filter from the query params", async function (assert) {
    await visit(
      '/admin/features/reports/reports/signups_with_groups?end_date=2018-07-16&filters=%7B"group"%3A88%7D&start_date=2018-06-16'
    );

    assert.strictEqual(
      selectKit(".group-filter .combo-box").header().value(),
      "88"
    );
  });
});
