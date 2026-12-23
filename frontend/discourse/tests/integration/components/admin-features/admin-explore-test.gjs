import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminExplore from "discourse/admin/components/admin-explore";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

module("Integration | Component | AdminExplore", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:current-user")
      .setProperties({ admin: true, moderator: false, staff: true });
  });

  test("lists features, also without a history, then a link to all of them", async function (assert) {
    pretender.get("/admin/features/history.json", () => response(500, {}));

    await render(<template><AdminExplore /></template>);

    assert.dom(".admin-explore .admin-feature-tile").exists();
    assert.dom(".admin-explore__all").hasAttribute("href", "/admin/features");
  });
});
