import { currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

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
