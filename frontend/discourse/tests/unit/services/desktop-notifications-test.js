import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  keyValueStore,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Service | desktop-notifications", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.user = logIn(this.owner);
    keyValueStore.setItem(userSubscriptionKey(this.user), "subscribed");
  });

  hooks.afterEach(function () {
    keyValueStore.remove(userSubscriptionKey(this.user));
  });

  test("reports push as enabled while the permission is granted", function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");

    const service = this.owner.lookup("service:desktop-notifications");

    assert.true(service.isEnabledPush);
  });

  test("does not report push as enabled once the permission is gone", function (assert) {
    sinon.stub(Notification, "permission").get(() => "default");

    const service = this.owner.lookup("service:desktop-notifications");

    assert.false(service.isEnabledPush);
    assert.false(service.isEnabled);
  });

  test("turning push off clears a choice the missing permission hides", async function (assert) {
    const subscription = {
      toJSON: () => ({ endpoint: "https://push.example.com/abc" }),
      unsubscribe: sinon.stub().resolves(true),
    };
    sinon.stub(navigator.serviceWorker, "ready").get(() =>
      Promise.resolve({
        pushManager: { getSubscription: () => Promise.resolve(subscription) },
      })
    );
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    sinon.stub(Notification, "permission").get(() => "default");
    pretender.post("/push_notifications/unsubscribe", () =>
      response({ success: "OK" })
    );

    const service = this.owner.lookup("service:desktop-notifications");
    await service.disable();

    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.user)),
      "false"
    );

    await waitUntil(() => subscription.unsubscribe.called);
    await settled();
  });
});
