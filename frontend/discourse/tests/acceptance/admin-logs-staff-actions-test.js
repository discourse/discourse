import { click, currentURL, fillIn, select, visit } from "@ember/test-helpers";
import { test } from "qunit";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

const ACTION = ".d-filter-controls__dropdown";
const SEARCH = ".d-filter-controls__input";
const RESET = ".d-filter-controls__reset";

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

  // parity: logs.staff-actions.filter.action
  test("filters by an action from the menu, until the filters are reset", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    assert.dom(RESET).isDisabled();
    await select(ACTION, "delete_topic");

    assert.strictEqual(requests.at(-1).action_name, "delete_topic");
    assert.strictEqual(requests.at(-1).action_id, "5");
    assert.dom(ACTION).hasValue("delete_topic");

    await click(RESET);
    assert.strictEqual(requests.at(-1).action_id, undefined);
    assert.dom(ACTION).hasValue("all");
    assert.false(currentURL().includes("filters="));
  });

  test("searches next to the action, and keeps the search in the URL", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    await select(ACTION, "delete_topic");
    await fillIn(SEARCH, " sam ");

    assert.strictEqual(requests.at(-1).search, "sam");
    assert.strictEqual(requests.at(-1).action_name, "delete_topic");

    assert.true(currentURL().includes(encodeURIComponent('"search":"sam"')));

    await click(RESET);
    assert.dom(SEARCH).hasValue("");
    assert.strictEqual(requests.at(-1).search, undefined);
    assert.strictEqual(requests.at(-1).action_name, undefined);
    assert.false(currentURL().includes("filters="));
  });

  test("a search opened from a link fills in the box", async function (assert) {
    const filters = encodeURIComponent('{"search":"sam"}');
    await visit(`/admin/logs/staff_action_logs?filters=${filters}`);

    assert.dom(SEARCH).hasValue("sam");
    assert.strictEqual(requests.at(-1).search, "sam");
  });

  // parity: logs.staff-actions.filter.from-row
  test("clicking an action or a person in a row filters by it", async function (assert) {
    await visit("/admin/logs/staff_action_logs");
    await click(".d-table__cell.--detail > .staff-logs__filter");
    assert.strictEqual(requests.at(-1).action_id, "3");
    assert.dom(ACTION).hasValue("change_site_setting");

    await click(".staff-user .staff-logs__filter");
    assert.strictEqual(requests.at(-1).acting_user, "admin");
    assert.strictEqual(
      requests.at(-1).action_id,
      "3",
      "next to the filter already there"
    );

    await click(".staff-action-logs-filter");
    assert.strictEqual(requests.at(-1).acting_user, undefined);
    assert.strictEqual(requests.at(-1).action_id, "3");

    await click(".staff-user .staff-logs__filter");
    await click(RESET);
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
