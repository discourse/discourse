import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Route | admin leave guard", function (hooks) {
  setupTest(hooks);

  for (const route of ["adminFeatures.item.tab", "adminAllSettings"]) {
    for (const leaves of [true, false]) {
      test(`leaving ${route} with unsaved settings ${leaves ? "goes on" : "stays"} as the leave guard answers`, async function (assert) {
        const tracker = this.owner.lookup(
          "service:site-setting-change-tracker"
        );
        tracker.add({ setting: "title", isSaving: false });
        sinon.stub(tracker, "confirmLeave").resolves(leaves);
        const transition = {
          from: { name: route },
          to: { name: "discovery.latest" },
          abort: sinon.stub(),
          retry: sinon.stub(),
        };

        await this.owner.lookup(`route:${route}`).willTransition(transition);

        assert.true(transition.abort.calledOnce, "holds the transition");
        assert.strictEqual(transition.retry.called, leaves);
      });
    }
  }
});
