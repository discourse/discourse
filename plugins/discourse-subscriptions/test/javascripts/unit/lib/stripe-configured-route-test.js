import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Unit | Lib | stripe-configured-route", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.owner
      .lookup("service:site")
      .set("discourse_subscriptions_stripe_configured", false);
    this.route = this.owner.lookup(
      "route:admin-plugins.show.discourse-subscriptions-coupons"
    );
    this.replaceWith = sinon.stub(this.route.router, "replaceWith");
  });

  function openFromFeature(route, item_id) {
    const parent = { name: "adminFeatures.item", params: { item_id } };
    route.beforeModel({
      from: { name: "adminFeatures.item.tab", params: {}, parent },
    });
  }

  test("without Stripe keys, a tab opens from the feature's other tabs", function (assert) {
    openFromFeature(this.route, "subscriptions");

    assert.false(this.replaceWith.called, "so it can explain what's missing");
  });

  test("without Stripe keys, a tab leads to Settings from another feature", function (assert) {
    openFromFeature(this.route, "chat");

    assert.true(
      this.replaceWith.calledOnceWithExactly(
        "adminPlugins.show.settings",
        "discourse-subscriptions"
      )
    );
  });
});
