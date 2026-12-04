import { click, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/d-select-helper";
import {
  disableVirtualization,
  enableVirtualization,
} from "discourse/ui-kit/-internals/windowing/virtualizer";
import WorkflowSettings from "discourse/plugins/discourse-workflows/admin/components/workflows/settings";

const FIELD = "[data-identifier='workflow-timezone'][data-trigger]";

module(
  "Integration | Component | Workflows | WorkflowSettings",
  function (hooks) {
    setupRenderingTest(hooks);

    hooks.afterEach(disableVirtualization);

    hooks.beforeEach(function () {
      this.siteSettings.enable_new_select_controls = true;
      this.saves = [];
      pretender.put(
        "/admin/plugins/discourse-workflows/workflows/1.json",
        (request) => {
          this.saves.push(decodeURIComponent(request.requestBody));
          return response({});
        }
      );
    });

    test("workflow settings: saves the time zone picked with the new select", async function (assert) {
      const workflow = { id: 1, timezone: "Europe/Paris" };

      await render(
        <template><WorkflowSettings @workflow={{workflow}} /></template>
      );

      assert.dSelect(FIELD).hasName("Paris, France");

      const select = dSelect(FIELD);
      await select.open();
      await select.search("lisbon");
      await select.select("Europe/Lisbon");

      assert.strictEqual(this.saves.length, 1);
      assert.true(
        this.saves[0].includes("workflow[timezone]=Europe/Lisbon"),
        "the picked zone is saved"
      );
    });

    test("workflow settings: pages through the error workflows and goes back to none", async function (assert) {
      const requests = [];
      pretender.get(
        "/admin/plugins/discourse-workflows/workflows.json",
        ({ queryParams }) => {
          requests.push(queryParams);
          const found = queryParams.filter === "zzz" ? [] : null;
          const page = queryParams.cursor
            ? [{ id: 3, name: "Page the on-call rider" }]
            : [
                { id: 9, name: "Tell the admins" },
                { id: 5, name: "Log the failure" },
              ];
          return response({
            workflows: found ?? page,
            meta: { total_rows_workflows: found ? 0 : 3 },
          });
        }
      );
      const workflow = {
        id: 1,
        timezone: "Europe/Paris",
        errorWorkflowId: 5,
        errorWorkflowName: "Log the failure",
      };
      const field = ".form-kit__field[data-name='errorWorkflowId'] .d-select";

      await render(
        <template><WorkflowSettings @workflow={{workflow}} /></template>
      );

      assert.dSelect(field).hasLabel("Log the failure");
      assert.strictEqual(requests.length, 0, "the held one is already named");

      enableVirtualization();
      await dSelect(field).open();
      await waitFor("[role='option'][data-value='3']");

      assert.strictEqual(requests[0].trigger_type, "error");
      assert.strictEqual(requests[0].exclude_id, "1");
      assert.strictEqual(requests[1].cursor, "5", "asks for what comes after");

      await dSelect(field).select(3);

      assert.true(this.saves.at(-1).includes("workflow[error_workflow_id]=3"));

      await dSelect(field).search("zzz");

      assert.dom(".d-select__empty").includesText("zzz");

      await dSelect(field).open();
      await dSelect(field).search("");
      await waitFor("[role='option'].--none");
      await click("[role='option'].--none");

      assert.false(this.saves.at(-1).includes("error_workflow_id]=3"));
    });
  }
);
