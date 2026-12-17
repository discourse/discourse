import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminHistory from "discourse/admin/components/admin-history";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminHistory", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.lookup("service:admin-features-history").visits = [
      { url: "/admin/features/appearance", title: "Appearance", at: 1 },
      { url: "/admin/users/list/active", title: "Users › All users", at: 2 },
    ].map((visit) => ({ ...visit, icon: "users", at: Date.now() - visit.at }));
  });

  test("lists visited pages newest first, filters and clears", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response({}));
    await render(<template><AdminHistory /></template>);

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });
    assert.dom(".admin-feature-tile__title").hasText("Users › All users");

    await fillIn(".admin-history__filter", "appear");
    assert.dom(".admin-feature-tile__title").exists({ count: 1 });

    await click(".admin-history__clear");
    assert.dom(".admin-history__empty").exists();
  });

  test("keeps the history when clearing fails", async function (assert) {
    pretender.delete("/admin/features/history.json", () => response(500, {}));
    await render(<template><AdminHistory /></template>);

    await click(".admin-history__clear");

    assert.dom(".admin-feature-tile__title").exists({ count: 2 });
  });
});
