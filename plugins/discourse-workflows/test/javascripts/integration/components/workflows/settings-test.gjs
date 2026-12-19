import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import WorkflowSettings from "discourse/plugins/discourse-workflows/admin/components/workflows/settings";

module("Integration | Component | Workflows | Settings", function (hooks) {
  setupRenderingTest(hooks);

  // parity: plugin-workflows.workflow.settings.timezone
  test("saves the workflow's timezone as soon as it is picked", async function (assert) {
    let body;
    pretender.put(
      "/admin/plugins/discourse-workflows/workflows/5.json",
      (request) => {
        body = new URLSearchParams(request.requestBody);
        return response({});
      }
    );
    const workflow = { id: 5, timezone: null };

    await render(
      <template><WorkflowSettings @workflow={{workflow}} /></template>
    );

    const timezone = selectKit(".workflows-settings .timezone-input");
    assert.strictEqual(timezone.header().value(), "UTC", "defaults to UTC");

    await timezone.expand();
    await timezone.fillInFilter("Paris");
    await timezone.selectRowByValue("Europe/Paris");

    assert.strictEqual(body.get("workflow[timezone]"), "Europe/Paris");
    assert.strictEqual(
      this.owner.lookup("service:toasts").activeToasts.length,
      1,
      "confirms the save"
    );
  });
});
