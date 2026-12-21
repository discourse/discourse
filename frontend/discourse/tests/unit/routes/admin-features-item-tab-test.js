import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Route | admin-features item tab", function (hooks) {
  setupTest(hooks);

  for (const leaves of [true, false]) {
    test(`leaving with unsaved settings ${leaves ? "goes on" : "stays"} as the leave guard answers`, async function (assert) {
      const tracker = this.owner.lookup("service:site-setting-change-tracker");
      tracker.add({ setting: "title", isSaving: false });
      sinon.stub(tracker, "confirmLeave").resolves(leaves);
      const transition = { abort: sinon.stub(), retry: sinon.stub() };

      await this.owner
        .lookup("route:adminFeatures.item.tab")
        .willTransition(transition);

      assert.true(transition.abort.calledOnce, "holds the transition");
      assert.strictEqual(transition.retry.called, leaves);
    });
  }
});
