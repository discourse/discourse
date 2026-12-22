import { click, currentURL, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("Admin - Logs - Staff actions", function (needs) {
  let actionName, requests;

  needs.user({ admin: true });
  needs.hooks.beforeEach(() => {
    actionName = "change_site_setting";
    requests = [];
  });
  needs.pretender((server, helper) => {
    server.get("/admin/logs/staff_action_logs", (request) => {
      requests.push(request.queryParams);
      return helper.response({
        staff_action_logs: [
          {
            id: 1,
            action_name: actionName,
            action: 3,
            subject: "title",
            created_at: "2026-01-06T00:00:00Z",
            details: "from: Old name\nto: New name",
            acting_user: { id: 1, username: "admin", avatar_template: "" },
          },
        ],
        extras: {
          user_history_actions: [
            { id: "change_site_setting", action_id: 3 },
            { id: "delete_topic", action_id: 5 },
          ],
        },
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

  // parity: logs.staff-actions.filter.action
  test("filters by an action from the menu, until the filter is removed", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    const actions = selectKit("#staff-action-logs-action-filter");
    await actions.expand();
    await actions.selectRowByValue("delete_topic");

    assert.strictEqual(requests.at(-1).action_name, "delete_topic");
    assert.strictEqual(requests.at(-1).action_id, "5");
    assert
      .dom(".staff-action-logs-filters")
      .includesText(i18n("admin.logs.staff_actions.actions.delete_topic"));

    await click(".staff-action-logs-filters .filter:not(.clear-filters)");
    assert.strictEqual(requests.at(-1).action_id, undefined);
    assert.dom("#staff-action-logs-action-filter").exists();
  });

  // parity: logs.staff-actions.filter.from-row
  test("clicking an action or a person in a row filters by it", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    await click(".d-table__cell.--detail > .staff-logs__filter");
    assert.strictEqual(requests.at(-1).action_id, "3");

    await click(".staff-user .staff-logs__filter");
    assert.strictEqual(requests.at(-1).acting_user, "admin");
    assert.strictEqual(
      requests.at(-1).action_id,
      "3",
      "next to the filter already there"
    );

    await click(".clear-filters");
    assert.strictEqual(requests.at(-1).action_id, undefined);
    assert.strictEqual(requests.at(-1).acting_user, undefined);
  });

  // parity: logs.staff-actions.details
  test("long details open in a window", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    assert.dom(".d-table__cell.details").doesNotIncludeText("Old name");

    await click(".staff-logs__show");
    assert.dom(".log-details-modal pre").hasText("from: Old name to: New name");
  });

  // parity: logs.staff-actions.theme-changes
  test("a changed theme shows what changed", async function (assert) {
    actionName = "change_theme";
    pretender.get("/admin/logs/staff_action_logs/1/diff", () =>
      response({ side_by_side: "<ins>new color</ins>" })
    );

    await visit("/admin/logs/staff_action_logs");
    await click(".staff-logs__show");

    assert.dom(".history-modal ins").hasText("new color");
  });
});
