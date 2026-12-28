import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { createHelperContext, helperContext } from "discourse/lib/helpers";
import logout from "discourse/lib/logout";
import {
  allowSubscriptionReuse,
  isPushNotificationsEnabled,
  keyValueStore,
  register,
  subscribe,
  unsubscribe,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

const VAPID_KEY = "1|2|3";

function fakeSubscription(endpoint) {
  return {
    endpoint,
    toJSON: () => ({ endpoint, keys: { p256dh: "p256dh", auth: "auth" } }),
    unsubscribe: sinon.stub().resolves(true),
  };
}

module("Unit | Lib | push-notifications", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    // the app boots logged out, which allows reusing a subscription
    keyValueStore.abandonLocal();
    this.originalHelperContext = helperContext();
    logIn(this.owner);
    this.currentUser = this.owner.lookup("service:current-user");
    this.choiceKey = userSubscriptionKey(this.currentUser);

    createHelperContext({
      ...(this.originalHelperContext || {}),
      capabilities: this.owner.lookup("service:capabilities"),
      currentUser: this.currentUser,
      keyValueStore: this.owner.lookup("service:key-value-store"),
      siteSettings: this.owner.lookup("service:site-settings"),
    });

    this.created = fakeSubscription("https://push.example.com/new");
    this.pushManager = {
      getSubscription: sinon.stub().resolves(null),
      subscribe: sinon.stub().resolves(this.created),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager: this.pushManager }));
    this.controller = { state: "activated" };
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => this.controller);
    sinon.stub(Notification, "permission").get(() => "granted");

    this.subscribed = [];
    this.unsubscribed = [];
    pretender.post("/push_notifications/subscribe", (request) => {
      const data = parsePostData(request.requestBody);
      this.subscribed.push(data);
      return response({ success: "OK", registered: !data.known_endpoint });
    });
    pretender.post("/push_notifications/unsubscribe", (request) => {
      this.unsubscribed.push(parsePostData(request.requestBody));
      return response({ success: "OK" });
    });
  });

  hooks.afterEach(function () {
    keyValueStore.abandonLocal();
    createHelperContext(this.originalHelperContext);
  });

  test("logout keeps the current user's push opt-in for this browser", function (assert) {
    const otherUser = { get: () => this.currentUser.id + 1 };
    const kvs = this.owner.lookup("service:key-value-store");

    keyValueStore.setItem(this.choiceKey, "subscribed");
    keyValueStore.setItem(userSubscriptionKey(otherUser), "subscribed");
    kvs.setItem("unrelated", "value");

    logout();

    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "subscribed");
    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(otherUser)),
      undefined
    );
    assert.strictEqual(kvs.getItem("unrelated"), undefined);
  });

  test("only a stored opt-in counts as enabled", function (assert) {
    for (const value of ["", "false"]) {
      keyValueStore.setItem(this.choiceKey, value);
      assert.false(isPushNotificationsEnabled(this.currentUser));
    }

    keyValueStore.setItem(this.choiceKey, "subscribed");
    assert.true(isPushNotificationsEnabled(this.currentUser));
  });

  test("Do Not Disturb does not change the opt-in", function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    sinon.stub(this.currentUser, "isInDoNotDisturb").returns(true);

    assert.true(isPushNotificationsEnabled(this.currentUser));
  });

  test("a subscription made with another server key is replaced", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const outdated = fakeSubscription("https://push.example.com/outdated");
    outdated.options = { applicationServerKey: new Uint8Array([9, 9]).buffer };
    this.pushManager.getSubscription.resolves(outdated);

    assert.true(await register(this.currentUser, VAPID_KEY));
    assert.true(await subscribe(null, VAPID_KEY, this.currentUser));

    assert.true(outdated.unsubscribe.calledTwice);
    assert.deepEqual(
      this.subscribed.map((data) => data.subscription.endpoint),
      [this.created.endpoint, this.created.endpoint]
    );
  });

  test("subscribe replaces a subscription left in the browser", async function (assert) {
    const leftover = fakeSubscription("https://push.example.com/leftover");
    this.pushManager.getSubscription.resolves(leftover);

    assert.true(await subscribe(null, VAPID_KEY, this.currentUser));

    assert.true(leftover.unsubscribe.calledBefore(this.pushManager.subscribe));
  });

  test("register continues when another tab never releases the lock", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const waiting = new AbortController();
    sinon.stub(AbortSignal, "timeout").returns(waiting.signal);
    let release;
    await new Promise((locked) => {
      navigator.locks.request("discourse-push-subscription", () => {
        locked();
        return new Promise((resolve) => (release = resolve));
      });
    });

    try {
      const registered = register(this.currentUser, VAPID_KEY);
      setTimeout(() => waiting.abort(), 10);

      assert.true(await registered);
      assert.true(this.pushManager.subscribe.calledOnce);
    } finally {
      release();
    }
  });

  test("register restores a subscription the browser dropped", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");

    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.deepEqual(
      Array.from(
        this.pushManager.subscribe.firstCall.args[0].applicationServerKey
      ),
      [1, 2, 3]
    );
    assert.deepEqual(
      this.subscribed.map((data) => data.subscription.endpoint),
      [this.created.endpoint]
    );
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "subscribed");
  });

  test("register names the user it acts for", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    this.pushManager.getSubscription.resolves(
      fakeSubscription("https://push.example.com/expired")
    );

    await register(this.currentUser, VAPID_KEY);

    const userId = String(this.currentUser.id);
    assert.deepEqual(
      this.subscribed.map((data) => data.user_id),
      [userId, userId]
    );
  });

  test("register keeps a subscription the server knows", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const existing = fakeSubscription("https://push.example.com/existing");
    this.pushManager.getSubscription.resolves(existing);
    pretender.post("/push_notifications/subscribe", (request) => {
      this.subscribed.push(parsePostData(request.requestBody));
      return response({ success: "OK", registered: true });
    });

    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.strictEqual(this.subscribed[0].known_endpoint, existing.endpoint);
    assert.true(existing.unsubscribe.notCalled);
    assert.true(this.pushManager.subscribe.notCalled);
  });

  for (const [ending, endLogin] of [
    ["logging out", logout],
    ["the session ends", allowSubscriptionReuse],
  ]) {
    test(`register keeps the browser's subscription when the same user returns after ${ending}`, async function (assert) {
      await subscribe(null, VAPID_KEY, this.currentUser);
      keyValueStore.setItem(this.choiceKey, "subscribed");
      this.pushManager.getSubscription.resolves(this.created);

      endLogin();
      assert.true(await register(this.currentUser, VAPID_KEY));

      assert.strictEqual(this.subscribed.at(-1).known_endpoint, undefined);
      assert.true(this.created.unsubscribe.notCalled);
      assert.true(this.pushManager.subscribe.calledOnce);

      assert.true(await register(this.currentUser, VAPID_KEY));
      assert.true(
        this.created.unsubscribe.calledOnce,
        "later checks still replace one the server dropped"
      );
    });
  }

  test("register replaces the subscription of another user whose session ended", async function (assert) {
    const previousUser = { id: this.currentUser.id + 1 };
    const previous = fakeSubscription("https://push.example.com/previous");
    this.pushManager.subscribe.onFirstCall().resolves(previous);
    await subscribe(null, VAPID_KEY, previousUser);
    this.pushManager.getSubscription.resolves(previous);
    keyValueStore.setItem(this.choiceKey, "subscribed");

    allowSubscriptionReuse();
    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.true(previous.unsubscribe.calledOnce);
    assert.strictEqual(
      this.subscribed.at(-1).subscription.endpoint,
      this.created.endpoint
    );
  });

  test("register does not reuse a subscription without a known owner", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const existing = fakeSubscription("https://push.example.com/existing");
    this.pushManager.getSubscription.resolves(existing);

    allowSubscriptionReuse();
    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.strictEqual(this.subscribed[0].known_endpoint, existing.endpoint);
    assert.true(existing.unsubscribe.calledOnce);
  });

  test("register replaces a subscription the server no longer uses", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const expired = fakeSubscription("https://push.example.com/expired");
    this.pushManager.getSubscription.resolves(expired);

    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.strictEqual(this.subscribed[0].known_endpoint, expired.endpoint);
    assert.true(expired.unsubscribe.calledBefore(this.pushManager.subscribe));
    assert.deepEqual(
      this.subscribed.map((data) => data.subscription.endpoint),
      [expired.endpoint, this.created.endpoint]
    );
  });

  test("register keeps the existing subscription when the server fails", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const existing = fakeSubscription("https://push.example.com/existing");
    this.pushManager.getSubscription.resolves(existing);
    pretender.post("/push_notifications/subscribe", () => response(500, {}));
    sinon.stub(console, "error");

    assert.true(await register(this.currentUser, VAPID_KEY));

    assert.true(existing.unsubscribe.notCalled);
  });

  test("register drops a new subscription the server did not accept", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    pretender.post("/push_notifications/subscribe", () => response(500, {}));
    sinon.stub(console, "error");

    assert.false(await register(this.currentUser, VAPID_KEY));

    assert.true(
      this.created.unsubscribe.calledOnce,
      "the next page load tries again"
    );
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "subscribed");
  });

  test("register drops a new subscription when push was turned off meanwhile", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    this.pushManager.subscribe = async () => {
      keyValueStore.setItem(this.choiceKey, "false");
      return this.created;
    };

    assert.false(await register(this.currentUser, VAPID_KEY));

    assert.true(this.created.unsubscribe.calledOnce);
    assert.strictEqual(this.subscribed.length, 0);
  });

  test("tabs opening together create a single subscription", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    const known = new Set();
    pretender.post("/push_notifications/subscribe", (request) => {
      const data = parsePostData(request.requestBody);
      if (data.known_endpoint && !known.has(data.known_endpoint)) {
        return response({ success: "OK", registered: false });
      }
      known.add(data.subscription.endpoint);
      return response({ success: "OK", registered: true });
    });
    this.pushManager.subscribe = sinon.spy(async () => {
      this.pushManager.getSubscription.resolves(this.created);
      return this.created;
    });

    const results = await Promise.all([
      register(this.currentUser, VAPID_KEY),
      register(this.currentUser, VAPID_KEY),
    ]);

    assert.deepEqual(results, [true, true]);
    assert.true(this.pushManager.subscribe.calledOnce);
    assert.true(this.created.unsubscribe.notCalled);
  });

  test("subscribe confirms only once the server accepts", async function (assert) {
    const callback = sinon.spy();

    assert.true(await subscribe(callback, VAPID_KEY, this.currentUser));
    assert.true(callback.calledOnce);
    assert.strictEqual(this.subscribed[0].send_confirmation, "true");

    pretender.post("/push_notifications/subscribe", () => response(429, {}));
    sinon.stub(console, "error");

    assert.false(await subscribe(callback, VAPID_KEY, this.currentUser));
    assert.true(callback.calledOnce);
    assert.true(this.created.unsubscribe.calledOnce);
  });

  test("opting out works when no service worker controls the page", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "subscribed");
    this.controller = null;

    await unsubscribe(this.currentUser, null, { optOut: true });

    assert.deepEqual(this.unsubscribed, [{ current_session: "true" }]);
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "");
  });
});
