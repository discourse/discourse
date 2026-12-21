import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { addAdminFeature } from "discourse/tests/helpers/admin-ia-helpers";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/analytics/reports/reports";

// A plugin feature whose own tab opens one report.
const SENTIMENT = {
  section: "analytics",
  item: { id: "sentiment-analysis", icon: "face-smile-beam" },
  tabs: [
    { id: "settings" },
    {
      id: "report",
      route: "adminReport",
      routeModels: ["sentiment_analysis"],
      moderator: true,
    },
  ],
};

function reports(needs, features = []) {
  needs.hooks.beforeEach(() => features.forEach(addAdminFeature));
  needs.pretender((server, helper) => {
    server.get("/admin/reports", () =>
      helper.response({
        reports: [
          {
            title: "Signups",
            description: "New accounts",
            type: "signups",
            dashboard_mounted: true,
            dashboard_mountable: true,
          },
          {
            title: "Topics",
            description: "New topics",
            type: "topics",
            dashboard_mounted: false,
            dashboard_mountable: true,
          },
        ],
      })
    );
    server.get("/permalink-check.json", () =>
      helper.response({
        found: false,
        html: "<div class='page-not-found'>not found</div>",
      })
    );
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

acceptance("Admin - Reports feature, new navigation off", function (needs) {
  needs.user({ admin: true });
  reports(needs);

  test("the reports list is today's page", async function (assert) {
    await visit("/admin/reports");

    assert.strictEqual(currentURL(), "/admin/reports");
    assert.dom(".admin-reports-list").includesText("Signups");
    assert.dom(".admin-feature-tab").doesNotExist();
    assert.dom(".admin-feature-reports").doesNotExist();
    assert.dom(".admin-report-dashboard-toggle").doesNotExist();
  });

  test("today's report page stays, and the page under the tab is not found", async function (assert) {
    await visit("/admin/reports/admin_logins");

    assert.strictEqual(currentURL(), "/admin/reports/admin_logins");
    assert.dom(".export-csv-btn").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    assert.dom(".back-button").hasAttribute("href", "/admin/reports");
    assert.dom(".admin-report-dashboard-toggle").doesNotExist();

    await visit(`${TAB}/admin_logins`);

    assert.dom(".page-not-found").exists();
    assert.dom(".export-csv-btn").doesNotExist();
  });

  test("a feature's own report stays on today's page", async function (assert) {
    await visit("/admin/reports/sentiment_analysis");

    assert.strictEqual(currentURL(), "/admin/reports/sentiment_analysis");
    assert.dom(".admin-feature-item").doesNotExist();
    assert.dom(".back-button").hasAttribute("href", "/admin/reports");
  });
});

acceptance("Admin - Reports feature, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  reports(needs);

  test("the Reports tab lists the reports, with its filter in the URL", async function (assert) {
    await visit("/admin/features/analytics/reports");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports"
    );
    assert
      .dom(".admin-feature-tab[data-tab-id='reports'] .admin-feature-reports")
      .includesText("Signups");
    assert.dom(".admin-feature-tab__page").doesNotExist();

    await fillIn(".d-filter-controls__input", "topics");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports?filter=topics"
    );
    assert.dom(".admin-feature-reports").doesNotIncludeText("Signups");

    await visit("/admin/features/analytics/reports/reports?filter=signups");

    assert.dom(".d-filter-controls__input").hasValue("signups");
    assert.dom(".admin-feature-reports").doesNotIncludeText("Topics");
  });

  test("each report is a row with its description and its group as a tag", async function (assert) {
    await visit(TAB);

    const row = ".admin-feature-reports__row[data-report-type='signups']";
    assert.dom(".admin-feature-reports__row").exists({ count: 2 });
    assert.dom(`${row} .admin-feature-reports__name`).hasText("Signups");
    assert
      .dom(`${row} .admin-feature-reports__description`)
      .hasText("New accounts");
    assert
      .dom(`${row} .admin-feature-reports__group`)
      .hasText(i18n("admin.reports.group_engagement"))
      .hasAttribute("title", i18n("admin.reports.filter_by_group"));
    assert.dom(".admin-reports-list").doesNotExist("not today's cards");
  });

  test("a report's group tag filters the list to that group", async function (assert) {
    await visit(TAB);
    await click(
      ".admin-feature-reports__row[data-report-type='topics'] .admin-feature-reports__group"
    );

    assert.strictEqual(currentURL(), `${TAB}?group=content`);
    assert.dom(".d-filter-controls__dropdown").hasValue("content");
    assert.dom(".admin-feature-reports__row").exists({ count: 1 });
    assert.dom(".admin-feature-reports__name").hasText("Topics");

    await select(".d-filter-controls__dropdown", "engagement");

    assert.strictEqual(currentURL(), `${TAB}?group=engagement`);
    assert.dom(".admin-feature-reports__name").hasText("Signups");
  });

  test("admins add reports to the dashboard from their rows", async function (assert) {
    await visit(TAB);

    assert
      .dom(
        ".admin-feature-reports__row[data-report-type='signups'] .admin-report-dashboard-toggle"
      )
      .hasText(i18n("admin.reports.dashboard.remove"));
    assert
      .dom(
        ".admin-feature-reports__row[data-report-type='topics'] .admin-report-dashboard-toggle"
      )
      .hasText(i18n("admin.reports.dashboard.add"));
  });

  test("today's reports page URL opens the tab", async function (assert) {
    await visit("/admin/reports");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports"
    );
    assert.dom(".admin-feature-reports").includesText("Signups");
  });
});

acceptance(
  "Admin - Reports feature, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    reports(needs);

    test("the list has no dashboard toggles", async function (assert) {
      await visit(TAB);

      assert.dom(".admin-feature-reports__row").exists({ count: 2 });
      assert.dom(".admin-report-dashboard-toggle").doesNotExist();
    });
  }
);

function crumbs() {
  return [
    ...document.querySelectorAll(
      ".admin-detail-page__breadcrumbs .d-breadcrumbs__item"
    ),
  ].map((item) => item.textContent.trim());
}

acceptance("Admin - Report pages, new navigation on", function (needs) {
  needs.user({ admin: true });
  needs.settings({ admin_new_navigation: true });
  reports(needs);

  test("a report opens under the Reports tab, and goes back to it", async function (assert) {
    await visit(TAB);
    await click(
      ".admin-feature-reports__row[data-report-type='signups'] .d-table__overview-link"
    );

    assert.strictEqual(currentURL(), `${TAB}/signups`);
    assert.deepEqual(crumbs(), ["Admin", "Analytics", "Reports", "Reports"]);
    assert.dom(".d-breadcrumbs").exists({ count: 1 });
    assert
      .dom(".back-button")
      .hasAttribute("href", TAB)
      .includesText(i18n("admin.reports.back"));

    await click(".back-button");

    assert.strictEqual(currentURL(), TAB);
  });

  test("today's report URL opens the report under the tab, with its query", async function (assert) {
    await visit("/admin/reports/admin_logins?mode=table");

    assert.strictEqual(currentURL(), `${TAB}/admin_logins?mode=table`);
    assert.dom(".export-csv-btn").exists();
  });

  test("admins add the report to the dashboard from its page", async function (assert) {
    pretender.get("/admin/reports", () =>
      response({
        reports: [
          {
            type: "admin_logins",
            dashboard_mounted: false,
            dashboard_mountable: true,
          },
        ],
      })
    );

    await visit(`${TAB}/admin_logins`);

    assert
      .dom(".admin-report .d-page-subheader .admin-report-dashboard-toggle")
      .hasText(i18n("admin.reports.dashboard.add"));
  });

  test("a report opened from the dashboard goes back to it", async function (assert) {
    await visit("/admin/dashboard?range=last_year");
    await visit("/admin/reports/admin_logins");

    assert.strictEqual(currentURL(), `${TAB}/admin_logins`);
    assert
      .dom(".back-button")
      .hasAttribute(
        "href",
        "/admin/features/analytics/dashboard/highlights?range=last_year"
      )
      .includesText(i18n("admin.reports.back_to_dashboard"));

    await click(".back-button");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/dashboard/highlights?range=last_year"
    );
  });
});

acceptance(
  "Admin - Report pages, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    reports(needs);

    test("today's report page stays", async function (assert) {
      await visit("/admin/reports/admin_logins");

      assert.strictEqual(currentURL(), "/admin/reports/admin_logins");
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    });
  }
);

const SENTIMENT_REPORT = `${TAB}/sentiment_analysis`;
const SENTIMENT_HEADER =
  ".admin-feature-item[data-feature-id='sentiment-analysis']";

acceptance(
  "Admin - A feature's own report, new navigation on",
  function (needs) {
    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    reports(needs, [SENTIMENT]);

    test("its tab shows the report in the feature's header and tabs", async function (assert) {
      await visit("/admin/features/analytics/sentiment-analysis/report");

      assert.strictEqual(currentURL(), SENTIMENT_REPORT);
      assert.dom(SENTIMENT_HEADER).exists();
      assert
        .dom(
          `${SENTIMENT_HEADER} .admin-feature-item__tab[data-tab-id='report']`
        )
        .hasClass("active");
      assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
      assert.dom(".d-breadcrumbs").exists({ count: 1 });
      assert.dom(".back-button").doesNotExist();
      assert.dom(".admin-report-page .admin-report").exists();
    });

    test("today's URL opens it under its feature", async function (assert) {
      await visit("/admin/reports/sentiment_analysis");

      assert.strictEqual(currentURL(), SENTIMENT_REPORT);
      assert.dom(SENTIMENT_HEADER).exists();
    });

    test("other reports stay under the Reports tab", async function (assert) {
      await visit(SENTIMENT_REPORT);
      await visit("/admin/reports/admin_logins");

      assert.strictEqual(currentURL(), `${TAB}/admin_logins`);
      assert.dom(".admin-feature-item").doesNotExist();
      assert.deepEqual(crumbs(), ["Admin", "Analytics", "Reports", "Reports"]);
      assert.dom(".back-button").hasAttribute("href", TAB);
    });
  }
);

acceptance(
  "Admin - A feature's own report, new navigation on, moderator",
  function (needs) {
    needs.user({ admin: false, moderator: true });
    needs.settings({ admin_new_navigation: true });
    reports(needs, [SENTIMENT]);

    test("its tab shows the report under the feature, and today's URL stays", async function (assert) {
      await visit("/admin/features/analytics/sentiment-analysis/report");

      assert.strictEqual(currentURL(), SENTIMENT_REPORT);
      assert.dom(SENTIMENT_HEADER).exists();

      await visit("/admin/reports/sentiment_analysis");

      assert.strictEqual(currentURL(), "/admin/reports/sentiment_analysis");
    });
  }
);
