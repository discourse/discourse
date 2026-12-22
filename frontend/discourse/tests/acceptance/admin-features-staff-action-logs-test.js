import { click, currentURL, fillIn, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/moderation/logs-and-screening/staff-actions";

function staffActionLogs(needs, state) {
  needs.hooks.beforeEach(() => {
    state.requests = [];
  });
  needs.pretender((server, helper) => {
    const logs = (request) => {
      state.requests.push(request.queryParams);
      return helper.response({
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
    };
    server.get("/admin/logs/staff_action_logs", logs);
    server.get("/admin/logs/staff_action_logs.json", logs);
    server.get("/admin/features/registry.json", () =>
      helper.response({
        adminFeatures: { redirects: [] },
        adminTabSettings: {},
      })
    );
  });
}

function filtersOf(url) {
  return JSON.parse(new URL(url, "http://x").searchParams.get("filters"));
}

acceptance(
  "Admin - Staff action logs feature, new navigation off",
  function (needs) {
    needs.user({ admin: true });
    staffActionLogs(needs, {});

    test("today's staff action logs page stays", async function (assert) {
      await visit("/admin/logs/staff_action_logs");

      assert.strictEqual(currentURL(), "/admin/logs/staff_action_logs");
      assert.dom(".staff-logs [data-user-history-id='1']").exists();
      assert.dom(".admin-feature-tab").doesNotExist();
    });
  }
);

acceptance(
  "Admin - Staff action logs feature, new navigation on",
  function (needs) {
    const state = {};

    needs.user({ admin: true });
    needs.settings({ admin_new_navigation: true });
    staffActionLogs(needs, state);

    test("the Staff actions tab lists and filters the logs in place", async function (assert) {
      await visit(TAB);

      assert.strictEqual(currentURL(), TAB);
      assert.dom(".admin-feature-tab__page").doesNotExist();
      assert
        .dom(
          ".admin-feature-tab[data-tab-id='staff-actions'] [data-user-history-id='1']"
        )
        .exists();

      await click(".staff-user .staff-logs__filter");

      assert.strictEqual(state.requests.at(-1).acting_user, "eviltrout");
      assert.true(currentURL().startsWith(`${TAB}?filters=`));
      assert.deepEqual(filtersOf(currentURL()), { acting_user: "eviltrout" });
      assert.dom(".staff-action-logs-filters").includesText("eviltrout");
    });

    test("the tab URL's filters are read", async function (assert) {
      const filters = encodeURIComponent('{"target_user":"sam"}');
      await visit(`${TAB}?filters=${filters}`);

      assert.strictEqual(state.requests.at(-1).target_user, "sam");
      assert.dom(".staff-action-logs-filters").includesText("sam");
    });

    // parity: logs.staff-actions.url-date-range
    test("today's URLs keep their date range, next to other filters", async function (assert) {
      const startDate = "2026-01-05T12:00:00.000Z";
      const endDate = "2026-01-07T12:00:00.000Z";
      const range = new URLSearchParams({ startDate, endDate });
      await visit(`/admin/logs/staff_action_logs?${range}`);

      assert.true(currentURL().startsWith(TAB));
      assert.strictEqual(state.requests.at(-1).start_date, startDate);
      assert.strictEqual(state.requests.at(-1).end_date, endDate);

      await click(".staff-user .staff-logs__filter");

      const params = new URL(currentURL(), "http://x").searchParams;
      assert.strictEqual(params.get("startDate"), startDate);
      assert.strictEqual(params.get("endDate"), endDate);
      assert.strictEqual(state.requests.at(-1).acting_user, "eviltrout");
      assert.strictEqual(state.requests.at(-1).start_date, startDate);
    });

    test("a changed date range is in the tab's URL", async function (assert) {
      await visit(TAB);
      await fillIn(
        ".staff-action-logs-controls__dates .from .date-picker",
        "2026-01-05"
      );

      const param = new URL(currentURL(), "http://x").searchParams.get(
        "startDate"
      );
      assert.strictEqual(
        moment(param).format("YYYY-MM-DD"),
        "2026-01-05",
        currentURL()
      );
      assert.strictEqual(state.requests.at(-1).start_date, param);
    });

    test("today's staff action logs URLs open the tab with their filters", async function (assert) {
      const filters = encodeURIComponent('{"acting_user":"sam"}');
      await visit(`/admin/logs/staff_action_logs?filters=${filters}`);

      assert.true(currentURL().startsWith(TAB));
      assert.deepEqual(filtersOf(currentURL()), { acting_user: "sam" });
      assert.strictEqual(state.requests.at(-1).acting_user, "sam");

      await visit("/admin/logs");

      assert.true(currentURL().startsWith(TAB));
      assert.dom(".admin-feature-tab [data-user-history-id='1']").exists();
    });
  }
);
