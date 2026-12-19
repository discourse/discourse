import { module, test } from "qunit";
import AdminSubscription from "discourse/plugins/discourse-subscriptions/discourse/models/admin-subscription";

module("Unit | Model | admin-subscription", function () {
  test("subscriptionUserPath", function (assert) {
    const subscription = AdminSubscription.create({
      metadata: { user_id: 7, username: "Eviltrout" },
    });

    assert.strictEqual(
      subscription.subscriptionUserPath,
      "/admin/users/7/Eviltrout",
      "it returns the user's admin page path"
    );
  });
});
