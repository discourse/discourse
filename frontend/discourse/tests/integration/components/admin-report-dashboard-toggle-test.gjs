import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminReportDashboardToggle from "discourse/admin/components/admin-report-dashboard-toggle";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { i18n } from "discourse-i18n";

module(
  "Integration | Component | AdminReportDashboardToggle",
  function (hooks) {
    setupRenderingTest(hooks);

    test("adds a report to the dashboard and removes it", async function (assert) {
      const requests = [];
      pretender.post("/admin/dashboard/reports/mount", (request) => {
        requests.push(["POST", request.requestBody]);
        return response(201, {});
      });
      pretender.delete("/admin/dashboard/reports/mount", (request) => {
        requests.push(["DELETE", request.queryParams]);
        return response(204, {});
      });
      const report = {
        type: "signups",
        dashboard_mounted: false,
        dashboard_mountable: true,
      };

      await render(
        <template><AdminReportDashboardToggle @report={{report}} /></template>
      );
      assert
        .dom(".admin-report-dashboard-toggle")
        .hasText(i18n("admin.reports.dashboard.add"))
        .hasAria("label", i18n("admin.reports.dashboard.add"));

      await click(".admin-report-dashboard-toggle");
      assert
        .dom(".admin-report-dashboard-toggle")
        .hasText(i18n("admin.reports.dashboard.remove"))
        .hasAria("label", i18n("admin.reports.dashboard.remove"));
      assert.strictEqual(
        requests[0][1],
        "source=core_report&identifier=signups",
        "mounts the core report"
      );

      await click(".admin-report-dashboard-toggle");
      assert
        .dom(".admin-report-dashboard-toggle")
        .hasText(i18n("admin.reports.dashboard.add"));
      assert.strictEqual(requests[1][0], "DELETE");
    });

    test("a report the dashboard can't show is disabled with the reason", async function (assert) {
      const report = {
        type: "storage_stats",
        dashboard_mounted: false,
        dashboard_mountable: false,
      };

      await render(
        <template><AdminReportDashboardToggle @report={{report}} /></template>
      );

      assert
        .dom(".admin-report-dashboard-toggle")
        .isDisabled()
        .hasAttribute("title", i18n("admin.reports.dashboard.unmountable"));
    });

    test("without a report, it loads the state of its type", async function (assert) {
      pretender.get("/admin/reports", () =>
        response({
          reports: [
            {
              type: "posts",
              dashboard_mounted: false,
              dashboard_mountable: true,
            },
            {
              type: "signups",
              dashboard_mounted: true,
              dashboard_mountable: true,
            },
            {
              type: "concept_activity",
              dashboard_mounted: false,
              dashboard_mountable: false,
            },
          ],
        })
      );

      await render(
        <template><AdminReportDashboardToggle @type="signups" /></template>
      );

      assert
        .dom(".admin-report-dashboard-toggle")
        .hasText(i18n("admin.reports.dashboard.remove"));

      await render(
        <template>
          <AdminReportDashboardToggle @type="concept_activity" />
        </template>
      );

      assert
        .dom(".admin-report-dashboard-toggle")
        .doesNotExist("nothing when the report can't be mounted");
    });
  }
);
