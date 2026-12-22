import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Admin - Logs - Staff actions", function (needs) {
  let requests;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => (requests = []));
  needs.pretender((server, helper) => {
    server.get("/admin/logs/staff_action_logs", (request) => {
      requests.push(request.queryParams);
      return helper.response({
        staff_action_logs: [
          {
            id: 1,
            action_name: "change_site_setting",
            action: 3,
            subject: "title",
            created_at: "2026-01-06T00:00:00Z",
            acting_user: { id: 1, username: "admin", avatar_template: "" },
          },
        ],
        extras: { user_history_actions: [] },
      });
    });
  });

  // parity: logs.staff-actions.url-date-range
  test("a date range in the URL filters the log and stays there", async function (assert) {
    await visit(
      "/admin/logs/staff_action_logs?startDate=2026-01-05T12%3A00%3A00.000Z&endDate=2026-01-07T12%3A00%3A00.000Z"
    );

    assert.strictEqual(
      requests.at(-1).start_date,
      "2026-01-05T12:00:00.000Z",
      "requests from the start date"
    );
    assert.strictEqual(
      requests.at(-1).end_date,
      "2026-01-07T12:00:00.000Z",
      "requests up to the end date"
    );

    await click(".staff-logs__content .staff-logs__filter[title=title]");

    assert.true(
      currentURL().includes("startDate=2026-01-05"),
      `keeps the range next to another filter: ${currentURL()}`
    );
    assert.strictEqual(requests.at(-1).subject, "title");
    assert.strictEqual(requests.at(-1).start_date, "2026-01-05T12:00:00.000Z");
  });
});
