import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import $ from "jquery";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  isPushNotificationsEnabled,
  keyValueStore,
  pendingRestoreKey,
  register,
  subscribe,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import Session from "discourse/models/session";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";

module("Unit | Lib | push-notifications | register", function (hooks) {
  setupTest(hooks);

  const user = {
    get: (key) => (key === "id" ? 42 : undefined),
    isInDoNotDisturb: () => false,
  };

  function revokedSubscription() {
    const endpoint = "https://permanently-removed.invalid/fcm/send/abc";
    return {
      endpoint,
      toJSON: () => ({ endpoint, keys: { p256dh: "p256dh", auth: "auth" } }),
      unsubscribe: sinon.stub().resolves(true),
    };
  }

  hooks.beforeEach(function () {
    this.subscribeRequests = [];
    pretender.post("/push_notifications/subscribe", (request) => {
      this.subscribeRequests.push(parsePostData(request.requestBody));
      return response({ success: "OK" });
    });

    this.pushManager = {
      subscription: null,
      getSubscription: sinon.spy(function () {
        return Promise.resolve(this.subscription);
      }),
      subscribe: sinon.spy(function () {
        this.subscription = {
          toJSON: () => ({
            endpoint: "restored",
            keys: { p256dh: "p256dh", auth: "auth" },
          }),
        };
        return Promise.resolve(this.subscription);
      }),
    };

    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager: this.pushManager }));
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    sinon.stub(Notification, "permission").get(() => "granted");
  });

  hooks.afterEach(function () {
    keyValueStore.remove(pendingRestoreKey(user));
    keyValueStore.remove(userSubscriptionKey(user));
  });

  for (const csrf of [true, false]) {
    test(`network loss during ${csrf ? "CSRF fetch" : "registration"} releases recovery`, async function (assert) {
      keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
      const token = Session.currentProp("csrfToken");
      Session.currentProp("csrfToken", csrf ? null : "token");
      sinon.stub(console, "error");
      sinon.stub($, "ajax").callsFake((url, options) => {
        assert.strictEqual(
          url,
          csrf ? "/session/csrf" : "/push_notifications/subscribe"
        );
        assert.true(options.timeout > 0, "the network wait is bounded");
        options.error(
          { readyState: 0, status: 0, getResponseHeader: () => null },
          "timeout"
        );
      });
      const result = await Promise.race([
        register(user, "1|2|3"),
        settled().then(() => "pending"),
      ]);
      Session.currentProp("csrfToken", token);
      assert.false(result, "recovery settles and allows fallback alerts");
    });
  }

  test("restores a subscription the browser dropped", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");

    await register(user, "1|2|3");
    await settled();

    assert.true(this.pushManager.subscribe.calledOnce);
    assert.deepEqual(
      Array.from(
        this.pushManager.subscribe.firstCall.args[0].applicationServerKey
      ),
      [1, 2, 3]
    );
    assert.strictEqual(
      this.subscribeRequests[0]?.subscription.endpoint,
      "restored"
    );
  });

  test("does not subscribe a user who turned push off", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "false");

    await register(user, "1|2|3");
    await settled();

    assert.true(this.pushManager.subscribe.notCalled);
    assert.strictEqual(this.subscribeRequests.length, 0);
  });

  test("resyncs an existing subscription without resubscribing", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    this.pushManager.subscription = {
      toJSON: () => ({
        endpoint: "existing",
        keys: { p256dh: "p256dh", auth: "auth" },
      }),
    };

    await register(user, "1|2|3");
    await settled();

    assert.true(this.pushManager.subscribe.notCalled);
    assert.strictEqual(
      this.subscribeRequests[0]?.subscription.endpoint,
      "existing"
    );
  });

  test("reports a failed restore so alerts can fall back", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    this.pushManager.subscribe = sinon.stub().rejects(new Error("offline"));
    sinon.stub(console, "error");

    const registered = await register(user, "1|2|3");

    assert.false(registered);
    assert.strictEqual(this.subscribeRequests.length, 0);
  });

  test("reports a restore the server did not accept", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    pretender.post("/push_notifications/subscribe", () => response(500, {}));
    sinon.stub(console, "error");

    const registered = await register(user, "1|2|3");

    assert.false(registered);
  });

  test("keeps reporting failure across boots until the server accepts the subscription", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    pretender.post("/push_notifications/subscribe", () => response(500, {}));
    sinon.stub(console, "error");

    assert.false(
      await register(user, "1|2|3"),
      "a failed restore enables the fallback"
    );
    assert.false(
      await register(user, "1|2|3"),
      "the next boot keeps the fallback when registration still fails"
    );

    pretender.post("/push_notifications/subscribe", () =>
      response({ success: "OK" })
    );

    assert.true(
      await register(user, "1|2|3"),
      "a later boot reports success once the server accepts the subscription"
    );
    assert.true(
      this.pushManager.subscribe.calledOnce,
      "subsequent boots reuse the restored browser subscription"
    );
  });

  test("treats a turned-off subscription as disabled", function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "false");
    assert.false(isPushNotificationsEnabled(user));

    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    assert.true(isPushNotificationsEnabled(user));
  });

  test("drops a restored subscription when push was turned off meanwhile", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    const restored = { unsubscribe: sinon.stub().resolves(true) };
    this.pushManager.subscribe = () => {
      keyValueStore.setItem(userSubscriptionKey(user), "false");
      return Promise.resolve(restored);
    };

    await register(user, "1|2|3");
    await settled();

    assert.true(restored.unsubscribe.calledOnce);
    assert.strictEqual(this.subscribeRequests.length, 0);
    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(user)),
      "false"
    );
  });

  test("enabling push reports a subscription the server did not accept", async function (assert) {
    pretender.post("/push_notifications/subscribe", () => response(429, {}));
    sinon.stub(console, "error");
    const callback = sinon.spy();

    const subscribed = await subscribe(callback, "1|2|3");

    assert.false(subscribed);
    assert.true(callback.notCalled);
  });

  test("enabling push confirms once the server accepts the subscription", async function (assert) {
    const callback = sinon.spy();

    const subscribed = await subscribe(callback, "1|2|3");

    assert.true(subscribed);
    assert.true(callback.calledOnce);
    assert.strictEqual(
      this.subscribeRequests[0]?.subscription.endpoint,
      "restored"
    );
  });

  test("replaces a revoked subscription the browser still holds", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    const revoked = revokedSubscription();
    this.pushManager.subscription = revoked;

    const registered = await register(user, "1|2|3");

    assert.true(registered);
    assert.true(revoked.unsubscribe.calledOnce);
    assert.true(this.pushManager.subscribe.calledOnce);
    assert.deepEqual(
      this.subscribeRequests.map((data) => data.subscription.endpoint),
      ["restored"]
    );
  });

  test("reports a restore that only yields a revoked endpoint", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    const revoked = revokedSubscription();
    this.pushManager.subscribe = sinon.stub().resolves(revoked);

    const registered = await register(user, "1|2|3");

    assert.false(registered);
    assert.true(revoked.unsubscribe.calledOnce);
    assert.strictEqual(this.subscribeRequests.length, 0);
  });

  test("enabling push reports a revoked endpoint as a failure", async function (assert) {
    const revoked = revokedSubscription();
    this.pushManager.subscribe = sinon.stub().resolves(revoked);
    const callback = sinon.spy();

    const subscribed = await subscribe(callback, "1|2|3");

    assert.false(subscribed);
    assert.true(callback.notCalled);
    assert.true(revoked.unsubscribe.calledOnce);
    assert.strictEqual(this.subscribeRequests.length, 0);
  });

  test("does not fall back when the subscription cannot be read", async function (assert) {
    keyValueStore.setItem(userSubscriptionKey(user), "subscribed");
    this.pushManager.getSubscription = sinon
      .stub()
      .rejects(new Error("storage"));
    sinon.stub(console, "error");

    const registered = await register(user, "1|2|3");
    await settled();

    assert.notStrictEqual(registered, false);
    assert.true(this.pushManager.subscribe.notCalled);
    assert.strictEqual(this.subscribeRequests.length, 0);
  });
});
