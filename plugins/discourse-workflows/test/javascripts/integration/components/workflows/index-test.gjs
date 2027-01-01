import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import WorkflowsIndex from "discourse/plugins/discourse-workflows/admin/components/workflows";

module(
  "Integration | Component | Workflows | index | new select controls",
  function (hooks) {
    setupRenderingTest(hooks);

    // parity: plugin-workflows.workflows.tag-filter.new-select-controls
    test("filters the workflows by the tags picked", async function (assert) {
      this.siteSettings.enable_new_select_controls = true;
      const requested = [];
      pretender.get(
        "/admin/plugins/discourse-workflows/workflows.json",
        (request) => {
          requested.push(request.queryParams.tags);
          return response({ workflows: [], meta: { total_rows_workflows: 0 } });
        }
      );
      const workflows = { totalRows: 1, content: [] };
      const workflowTags = [
        { id: 1, name: "billing", workflow_count: 1 },
        { id: 2, name: "ops", workflow_count: 2 },
      ];

      await render(
        <template>
          <WorkflowsIndex
            @workflows={{workflows}}
            @workflowTags={{workflowTags}}
          />
        </template>
      );

      const tags = dSelect(".workflows-index__tag-filter");
      await tags.open();
      assert
        .dom(tags.optionElement("ops"))
        .includesText("2", "each tag shows how many workflows use it");

      await tags.select("ops");
      await tags.select("billing");
      assert
        .dSelect(tags)
        .hasChips(["ops", "billing"], "tags are held by name");
      assert.deepEqual(
        requested,
        ["ops", "ops,billing"],
        "each pick filters the workflows"
      );
    });
  }
);
