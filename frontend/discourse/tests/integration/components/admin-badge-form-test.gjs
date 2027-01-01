import { click, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminBadgeForm from "discourse/admin/components/admin-badge-form";
import Badge from "discourse/models/badge";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminBadgeForm", function (hooks) {
  setupRenderingTest(hooks);

  test("deleting an unsaved badge hands back to the caller", async function (assert) {
    const badge = Badge.create({ name: "New badge" });
    const onDeleted = (deleted) => assert.step(deleted.name);

    await render(
      <template>
        <AdminBadgeForm @badge={{badge}} @onDeleted={{onDeleted}} />
      </template>
    );
    await click(".badge-form__delete-badge-btn");

    assert.verifySteps(["New badge"]);
  });
});
