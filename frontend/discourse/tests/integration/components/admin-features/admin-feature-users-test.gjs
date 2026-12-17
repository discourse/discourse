import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUsers from "discourse/admin/components/admin-feature-users";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureUsers", function (hooks) {
  setupRenderingTest(hooks);

  test("shows today's users list and switches lists in place", async function (assert) {
    ["active", "suspended"].forEach((query) =>
      pretender.get(`/admin/users/list/${query}.json`, () => {
        assert.step(query);
        return response([
          { id: 1, username: "eviltrout", avatar_template: "" },
        ]);
      })
    );

    await render(<template><AdminFeatureUsers /></template>);
    assert.dom(".users-list.active").exists();

    await click(".admin-feature-users__lists input[value='suspended']");

    assert.dom(".users-list.suspended").exists();
    assert.verifySteps(["active", "suspended"]);
  });

  test("exports the selected list", async function (assert) {
    this.currentUser.set("admin", true);
    pretender.get("/admin/users/list/active.json", () => response([]));
    pretender.post("/export_csv/export_entity.json", (request) => {
      assert.step(
        new URLSearchParams(request.requestBody).get("args[trust_level]")
      );
      return response({});
    });

    await render(<template><AdminFeatureUsers /></template>);
    await click(".admin-users__header-export-users");

    assert.verifySteps(["active"]);
  });
});
