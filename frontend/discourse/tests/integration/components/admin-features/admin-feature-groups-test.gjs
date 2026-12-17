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
});
