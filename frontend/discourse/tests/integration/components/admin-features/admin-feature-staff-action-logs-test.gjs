import { click, render } from "@ember/test-helpers";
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
  }
);
