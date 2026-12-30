import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { createHelperContext, helperContext } from "discourse/lib/helpers";
import logout from "discourse/lib/logout";
import {
  keyValueStore,
  register,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Lib | push-notifications", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.originalHelperContext = helperContext();
    logIn(this.owner);
    this.currentUser = this.owner.lookup("service:current-user");

    createHelperContext({
      ...(this.originalHelperContext || {}),
      capabilities: this.owner.lookup("service:capabilities"),
      currentUser: this.currentUser,
      keyValueStore: this.owner.lookup("service:key-value-store"),
      siteSettings: this.owner.lookup("service:site-settings"),
    });
  });

  hooks.afterEach(function () {
    keyValueStore.abandonLocal();
    createHelperContext(this.originalHelperContext);
  });

  test("logout keeps the current user's push opt-in for this browser", function (assert) {
    const otherUser = { get: () => this.currentUser.id + 1 };
    const kvs = this.owner.lookup("service:key-value-store");

    keyValueStore.setItem(userSubscriptionKey(this.currentUser), "subscribed");
    keyValueStore.setItem(userSubscriptionKey(otherUser), "subscribed");
    kvs.setItem("unrelated", "value");

    logout();

    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.currentUser)),
      "subscribed"
    );
    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(otherUser)),
      undefined
    );
    assert.strictEqual(kvs.getItem("unrelated"), undefined);
  });

  test("register clears the opt-in when the browser has no push subscription", async function (assert) {
    const pushManager = { getSubscription: () => Promise.resolve(null) };
    sinon.stub(navigator, "serviceWorker").get(() => ({
      controller: { state: "activated" },
      ready: Promise.resolve({ pushManager }),
      addEventListener() {},
    }));
    sinon.stub(Notification, "permission").get(() => "granted");

    keyValueStore.setItem(userSubscriptionKey(this.currentUser), "subscribed");

    try {
      await register(this.currentUser, null, null);
    } finally {
      sinon.restore();
    }

    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.currentUser)),
      ""
    );
  });
});
