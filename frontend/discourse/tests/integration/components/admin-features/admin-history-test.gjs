import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHistory from "discourse/admin/components/admin-history";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminHistory", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    const history = this.owner.lookup("service:admin-features-history");
    history.clear();
    history.record({
      url: "/admin/features/appearance",
      title: "Appearance",
      icon: "paintbrush",
    });
    history.record({
      url: "/admin/users/list/active",
      title: "Users › All users",
      icon: "users",
    });
  });

  test("lists visited pages newest first, filters and clears", async function (assert) {
    await render(<template><AdminHistory /></template>);

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });
    assert.dom(".admin-feature-tile__title").hasText("Users › All users");

    await fillIn(".admin-history__filter", "appear");
    assert.dom(".admin-feature-tile__title").exists({ count: 1 });

    await click(".admin-history__clear");
    assert.dom(".admin-history__empty").exists();
  });
});
