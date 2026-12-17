import { tracked } from "@glimmer/tracking";
import { fillIn, render, waitFor } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminFeatureGroups from "discourse/admin/components/admin-feature-groups";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminFeatureGroups", function (hooks) {
  setupRenderingTest(hooks);

  test("shows today's groups list and filters it in place", async function (assert) {
    const groups = ({ queryParams: { filter } }) =>
      response({
        groups: [{ id: filter ? 2 : 1, name: filter || "everyone" }],
        extras: { type_filters: [] },
        total_rows_groups: 1,
      });
    pretender.get("/groups", groups);
    pretender.get("/groups.json", groups);

    await render(<template><AdminFeatureGroups /></template>);
    assert.dom(".group-box").hasAttribute("data-group-name", "everyone");

    await fillIn(".groups-header-filters-name", "mods");
    await waitFor(".group-box[data-group-name='mods']");

    assert.dom(".group-box").exists({ count: 1 });
  });

  test("starts from the tab's query params and reports filter changes", async function (assert) {
    pretender.get("/groups.json", ({ queryParams: { filter, type } }) => {
      assert.step(`${filter} ${type}`);
      return response({
        groups: [],
        extras: { type_filters: [] },
        total_rows_groups: 0,
      });
    });
    const params = new (class {
      @tracked values = { filter: "mods", type: "custom" };
      change = (changes) => (this.values = { ...this.values, ...changes });
    })();

    await render(
      <template>
        <AdminFeatureGroups
          @onChangeQueryParams={{params.change}}
          @queryParams={{params.values}}
        />
      </template>
    );
    await fillIn(".groups-header-filters-name", "staff");
    await waitFor(".groups-header-filters-name");

    assert.verifySteps(["mods custom", "staff custom"]);
    assert.strictEqual(params.values.filter, "staff");
  });
});
