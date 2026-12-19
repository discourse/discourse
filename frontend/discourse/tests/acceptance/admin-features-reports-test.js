import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

const TAB = "/admin/features/analytics/reports/reports";

function reports(needs) {
  needs.pretender((server, helper) => {
    server.get("/admin/reports", () =>
      helper.response({
        reports: [
          { title: "Signups", description: "New accounts", type: "signups" },
          { title: "Topics", description: "New topics", type: "topics" },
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
        adminFeatures: { features: [], tabs: [], redirects: [] },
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
  });

  test("today's report page stays, and the page under the tab is not found", async function (assert) {
    await visit("/admin/reports/admin_logins");

    assert.strictEqual(currentURL(), "/admin/reports/admin_logins");
    assert.dom(".export-csv-btn").exists();
    assert.dom(".admin-detail-page__breadcrumbs").doesNotExist();
    assert.dom(".back-button").hasAttribute("href", "/admin/reports");

    await visit(`${TAB}/admin_logins`);

    assert.dom(".page-not-found").exists();
    assert.dom(".export-csv-btn").doesNotExist();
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
      .dom(".admin-feature-tab[data-tab-id='reports'] .admin-reports-list")
      .includesText("Signups");
    assert.dom(".admin-feature-tab__page").doesNotExist();

    await fillIn(".d-filter-controls__input", "topics");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports?filter=topics"
    );
    assert.dom(".admin-reports-list").doesNotIncludeText("Signups");

    await visit("/admin/features/analytics/reports/reports?filter=signups");

    assert.dom(".d-filter-controls__input").hasValue("signups");
    assert.dom(".admin-reports-list").doesNotIncludeText("Topics");
  });

  test("today's reports page URL opens the tab", async function (assert) {
    await visit("/admin/reports");

    assert.strictEqual(
      currentURL(),
      "/admin/features/analytics/reports/reports"
    );
    assert.dom(".admin-reports-list").includesText("Signups");
  });
});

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
    await click(".admin-reports-list .admin-section-landing-item");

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

  test("a report opened from the dashboard goes back to it", async function (assert) {
    await visit("/admin/dashboard");
    await visit("/admin/reports/admin_logins");

    assert.strictEqual(currentURL(), `${TAB}/admin_logins`);
    assert
      .dom(".back-button")
      .hasAttribute("href", "/admin/dashboard")
      .includesText(i18n("admin.reports.back_to_dashboard"));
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
