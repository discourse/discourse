import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureStaffActionLogs from "discourse/admin/components/admin-feature-staff-action-logs";
import { TabQueryParams } from "discourse/tests/helpers/admin-ia-helpers";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module(
  "Integration | Component | AdminFeatureStaffActionLogs",
  function (hooks) {
    setupRenderingTest(hooks);

    test("lists staff actions and filters by staff user in place", async function (assert) {
      pretender.get("/admin/logs/staff_action_logs", (request) => {
        assert.step(request.queryParams.acting_user ?? "all");
        return response({
          staff_action_logs: [
            {
              id: 1,
              action_name: "change_site_setting",
              acting_user: { id: 1, username: "eviltrout" },
              created_at: "2026-12-01T00:00:00Z",
            },
          ],
          extras: { user_history_actions: [] },
        });
      });

      await render(<template><AdminFeatureStaffActionLogs /></template>);
      assert.dom(".staff-logs [data-user-history-id]").exists();

      await click(".staff-user .staff-logs__filter");
      assert.dom(".staff-action-logs-filters").includesText("eviltrout");
      assert.verifySteps(["all", "eviltrout"]);
    });

    test("keeps the filters in the tab's query params", async function (assert) {
      pretender.get("/admin/logs/staff_action_logs", (request) => {
        assert.step(request.queryParams.target_user);
        return response({
          staff_action_logs: [
            {
              id: 1,
              action_name: "change_site_setting",
              acting_user: { id: 1, username: "eviltrout" },
              created_at: "2026-12-01T00:00:00Z",
            },
          ],
          extras: { user_history_actions: [] },
        });
      });
      const params = new TabQueryParams({ filters: '{"target_user":"sam"}' });

      await render(
        <template>
          <AdminFeatureStaffActionLogs
            @onChangeQueryParams={{params.change}}
            @queryParams={{params.values}}
          />
        </template>
      );
      await click(".staff-user .staff-logs__filter");

      assert.verifySteps(["sam", "sam"]);
      assert.deepEqual(JSON.parse(params.values.filters), {
        target_user: "sam",
        acting_user: "eviltrout",
      });
    });

    test("keeps the date range in the tab's query params", async function (assert) {
      const requests = [];
      pretender.get("/admin/logs/staff_action_logs", (request) => {
        requests.push(request.queryParams);
        return response({
          staff_action_logs: [],
          extras: { user_history_actions: [] },
        });
      });
      const params = new TabQueryParams({
        startDate: "2026-01-05T12:00:00.000Z",
        endDate: "2026-01-07T12:00:00.000Z",
      });

      await render(
        <template>
          <AdminFeatureStaffActionLogs
            @onChangeQueryParams={{params.change}}
            @queryParams={{params.values}}
          />
        </template>
      );
      assert.strictEqual(requests.at(-1).start_date, params.values.startDate);
      assert.strictEqual(requests.at(-1).end_date, params.values.endDate);

      await fillIn(
        ".staff-action-logs-controls__dates .from input",
        "2026-01-06"
      );
      assert.true(params.values.startDate.startsWith("2026-01-06"));
      assert.strictEqual(requests.at(-1).start_date, params.values.startDate);
    });
  }
);
