import { setupTest } from "ember-qunit";
import { module, test } from "qunit";

module("Unit | Controller | admin-features/item/tab", function (hooks) {
  setupTest(hooks);

  test("hands the tab's query params to its page", function (assert) {
    const controller = this.owner.lookup("controller:admin-features/item/tab");

    assert.deepEqual(controller.tabQueryParams, { type: null });

    controller.set("type", "support");

    assert.deepEqual(controller.tabQueryParams, { type: "support" });
  });

  test("changes only the query params the tab declares", function (assert) {
    const controller = this.owner.lookup("controller:admin-features/item/tab");

    controller.changeTabQueryParams({ type: "support", other: "x" });

    assert.strictEqual(controller.type, "support");
    assert.false("other" in controller.tabQueryParams);

    controller.changeTabQueryParams({ type: undefined });

    assert.strictEqual(controller.type, null, "a cleared param is removed");
  });
});
