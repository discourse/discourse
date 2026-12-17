import { tracked } from "@glimmer/tracking";
import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureUsers from "discourse/admin/components/admin-feature-users";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

// Stands in for the tab's query params.
class QueryParams {
  @tracked values;

  change = (changes) => (this.values = { ...this.values, ...changes });

  constructor(values = {}) {
    this.values = values;
  }
}

module("Integration | Component | AdminFeatureUsers", function (hooks) {
  setupRenderingTest(hooks);

  test("switches lists through the list query param", async function (assert) {
    ["active", "suspended"].forEach((query) =>
      pretender.get(`/admin/users/list/${query}.json`, () => {
        assert.step(query);
        return response([
          { id: 1, username: "eviltrout", avatar_template: "" },
        ]);
      })
    );
    const params = new QueryParams();

    await render(
      <template>
        <AdminFeatureUsers
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    assert.dom(".users-list.active").exists();

    await click(".admin-feature-users__lists input[value='suspended']");

    assert.strictEqual(params.values.list, "suspended");
    assert.dom(".users-list.suspended").exists();
    assert.verifySteps(["active", "suspended"]);
  });

  test("starts from the list, filter and order in the URL", async function (assert) {
    pretender.get("/admin/users/list/staff.json", (request) => {
      const { filter, order, asc } = request.queryParams;
      assert.step(`${filter} ${order} ${asc}`);
      return response([]);
    });
    const params = new QueryParams({
      list: "staff",
      filter: "sam",
      order: "username",
      asc: "true",
    });

    await render(
      <template><AdminFeatureUsers @queryParams={{params.values}} /></template>
    );

    assert.verifySteps(["sam username true"]);
  });

  test("exports the selected list", async function (assert) {
    this.currentUser.set("admin", true);
    pretender.get("/admin/users/list/new.json", () => response([]));
    pretender.post("/export_csv/export_entity.json", (request) => {
      assert.step(
        new URLSearchParams(request.requestBody).get("args[trust_level]")
      );
      return response({});
    });
    const params = new QueryParams({ list: "new" });

    await render(
      <template><AdminFeatureUsers @queryParams={{params.values}} /></template>
    );
    await click(".admin-users__header-export-users");

    assert.verifySteps(["new"]);
  });
});
