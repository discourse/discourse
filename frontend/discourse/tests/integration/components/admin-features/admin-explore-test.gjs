import { render, settled, waitFor } from "@ember/test-helpers";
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

  test("lists all the features, then a link to every one there is", async function (assert) {
    pretender.get("/admin/features/explore.json", () =>
      response({
        features: ["badges", "webhooks", "google-login", "user-fields"],
      })
    );

    await render(<template><AdminExplore /></template>);

    assert.dom(".admin-explore .admin-feature-tile").exists({ count: 4 });
    assert.dom(".admin-explore__all").hasAttribute("href", "/admin/features");
  });

  test("says when it can't load", async function (assert) {
    pretender.get("/admin/features/explore.json", () => response(500, {}));

    await render(<template><AdminExplore /></template>);

    assert.dom(".admin-load-error").exists();
  });

  test("waits for the features before saying there are none", async function (assert) {
    let answer;
    pretender.get(
      "/admin/features/explore.json",
      () => new Promise((resolve) => (answer = resolve))
    );

    render(<template><AdminExplore /></template>);
    await waitFor(".admin-explore .spinner");
    assert.dom(".admin-explore__empty").doesNotExist();

    answer(response({ features: [] }));
    await settled();
    assert.dom(".admin-explore__empty").exists();
  });
});
