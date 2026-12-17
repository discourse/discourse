import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureApiKeys from "discourse/admin/components/admin-feature-api-keys";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureApiKeys", function (hooks) {
  setupRenderingTest(hooks);

  test("lists keys and sorts in place", async function (assert) {
    pretender.get("/admin/api/keys", ({ queryParams }) => {
      assert.step(`${queryParams.order ?? "default"} ${queryParams.asc ?? ""}`);
      return response({
        keys: [{ id: 1, scope_mode: "global", truncated_key: "abcd" }],
        total_rows_keys: 1,
      });
    });

    await render(<template><AdminFeatureApiKeys /></template>);
    assert.dom(".admin-api_keys__items").exists();

    await click(".admin-api_keys__sort-button");
    assert.verifySteps(["default ", "created_at true"]);
  });
});
