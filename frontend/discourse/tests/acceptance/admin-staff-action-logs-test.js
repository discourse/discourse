import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

const ACTION = ".staff-action-logs-action-filter";

acceptance(
  "Admin - Staff Action Logs with the new select controls",
  function (needs) {
    let requestedFilters;

    needs.user();
    needs.settings({ enable_new_select_controls: true });
    needs.hooks.beforeEach(() => (requestedFilters = []));
    needs.pretender((server, helper) => {
      server.get("/admin/logs/staff_action_logs", (request) => {
        const { action_name, action_id } = request.queryParams;
        requestedFilters.push({ action_name, action_id });
        return helper.response({
          staff_action_logs: [],
          extras: {
            user_history_actions: [
              { id: "change_site_setting", action_id: 3 },
              { id: "delete_user", action_id: 1 },
            ],
          },
        });
      });
    });

    test("the action filter is a typeahead named by its purpose, offering all actions", async function (assert) {
      await visit("/admin/logs/staff_action_logs");

      assert.dom(ACTION).hasClass("--typeahead");
      const action = dSelect(ACTION);
      assert
        .dom(action.combobox())
        .hasAttribute(
          "aria-label",
          i18n("admin.logs.staff_actions.action_filter")
        );

      await action.open();
      assert
        .dom(action.optionElement(""))
        .hasText(i18n("admin.logs.staff_actions.all"));
      assert.strictEqual(
        action.option("change_site_setting").label,
        i18n("admin.logs.staff_actions.actions.change_site_setting")
      );
    });

    test("picking an action filters the logs by it", async function (assert) {
      await visit("/admin/logs/staff_action_logs");
      await dSelect(ACTION).select("change_site_setting");

      assert.deepEqual(requestedFilters.at(-1), {
        action_name: "change_site_setting",
        action_id: "3",
      });
      assert.dom(ACTION).doesNotExist("the filter shows as a button instead");

      await click(".clear-filters");
      assert.dom(ACTION).exists("clearing brings the select back");
      assert.dSelect(ACTION).hasNoSelection();
    });
  }
);
