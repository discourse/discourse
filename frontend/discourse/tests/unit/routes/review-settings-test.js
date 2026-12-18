import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { REVIEW_SETTINGS_TAB } from "discourse/routes/review/settings";

module("Unit | Route | review settings", function (hooks) {
  setupTest(hooks);

  test("opens the Review › Settings tab, which exists", function (assert) {
    const route = this.owner.lookup("route:review.settings");
    const replaceWith = sinon.stub(route.router, "replaceWith");

    route.beforeModel();

    assert.deepEqual(replaceWith.firstCall.args, [REVIEW_SETTINGS_TAB]);
    const [sectionId, itemId, tabId] = REVIEW_SETTINGS_TAB.split("/").slice(3);
    assert.true(
      adminIaSections()
        .find((section) => section.id === sectionId)
        ?.items.find((item) => item.id === itemId)
        ?.tabs.some((tab) => tab.id === tabId)
    );
  });
});
