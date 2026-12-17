import { render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureProblemChecks from "discourse/admin/components/admin-feature-problem-checks";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureProblemChecks", function (hooks) {
  setupRenderingTest(hooks);

  test("lists today's problem checks in the tab", async function (assert) {
    pretender.get("/admin/problem_checks.json", () =>
      response([
        { id: 1, identifier: "rails_env", status: "passing", ignored: false },
        { id: 2, identifier: "s3_backup", status: "failing", ignored: false },
      ])
    );

    await render(<template><AdminFeatureProblemChecks /></template>);
    await waitFor(".admin-problem-checks__items");

    assert.dom(".admin-problem-checks__items .d-table__body tr").exists({
      count: 2,
    });
  });
});
