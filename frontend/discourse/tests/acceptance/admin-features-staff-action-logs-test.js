import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const TAB = "/admin/features/moderation/logs-and-screening/staff-actions";
const SEARCH = ".admin-feature-tab .d-filter-controls__input";
const ACTION = ".admin-feature-tab .d-filter-controls__dropdown";
const RESET = ".admin-feature-tab .d-filter-controls__reset";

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
        extras: {
          user_history_actions: [{ id: "delete_topic", action_id: 5 }],
        },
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
      assert.dom(".staff-action-logs-controls").exists();
      assert.dom(".d-filter-controls").doesNotExist();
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
      assert.dom(".staff-action-logs-row-filters").includesText("eviltrout");
    });

    test("the tab URL's filters are read", async function (assert) {
      const filters = encodeURIComponent('{"target_user":"sam"}');
      await visit(`${TAB}?filters=${filters}`);

      assert.strictEqual(state.requests.at(-1).target_user, "sam");
      assert.dom(".staff-action-logs-row-filters").includesText("sam");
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
      await click(".d-page-header .db-date-range__trigger");
      await click(".d-date-range-picker__preset:nth-child(2)");

      const param = new URL(currentURL(), "http://x").searchParams.get(
        "startDate"
      );
      assert.strictEqual(
        moment(param).format("YYYY-MM-DD"),
        moment().subtract(6, "days").format("YYYY-MM-DD"),
        currentURL()
      );
      assert.strictEqual(state.requests.at(-1).start_date, param);

      await click(".d-page-header .db-date-range__trigger");
      await click(".d-date-range-picker__preset:first-child");
      assert.strictEqual(currentURL(), TAB, "for all time");
      assert.strictEqual(state.requests.at(-1).start_date, undefined);
    });

    test("searches next to the action, until the filters are reset", async function (assert) {
      await visit(TAB);
      await select(ACTION, "delete_topic");
      await fillIn(SEARCH, " sam ");

      assert.strictEqual(state.requests.at(-1).search, "sam");
      assert.strictEqual(state.requests.at(-1).action_id, "5");
      assert.deepEqual(filtersOf(currentURL()), {
        action_name: "delete_topic",
        action_id: 5,
        search: "sam",
      });

      await click(".staff-user .staff-logs__filter");
      await click(RESET);
      assert.dom(SEARCH).hasValue("");
      assert.dom(ACTION).hasValue("all");
      assert.dom(".staff-action-logs-row-filters").doesNotExist();
      assert.strictEqual(state.requests.at(-1).search, undefined);
      assert.strictEqual(state.requests.at(-1).action_name, undefined);
      assert.strictEqual(currentURL(), TAB);
    });

    test("shows the action picked after resetting the tab URL's filters", async function (assert) {
      const filters = encodeURIComponent(
        '{"action_name":"change_site_setting","action_id":3}'
      );
      await visit(`${TAB}?filters=${filters}`);

      assert.dom(ACTION).hasValue("change_site_setting");

      await click(RESET);
      await select(ACTION, "delete_topic");

      assert.dom(ACTION).hasValue("delete_topic");
      assert.dom(RESET).isEnabled();
      assert.deepEqual(filtersOf(currentURL()), {
        action_name: "delete_topic",
        action_id: 5,
      });
    });

    test("a search opened from a link fills in the box", async function (assert) {
      const filters = encodeURIComponent('{"search":"sam"}');
      await visit(`${TAB}?filters=${filters}`);

      assert.dom(SEARCH).hasValue("sam");
      assert.strictEqual(state.requests.at(-1).search, "sam");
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
