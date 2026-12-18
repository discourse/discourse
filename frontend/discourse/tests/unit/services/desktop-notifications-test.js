import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  consentPromptDismissedKey,
  keyValueStore,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Service | desktop-notifications", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.user = logIn(this.owner);
    this.choiceKey = userSubscriptionKey(this.user);
    keyValueStore.setItem(this.choiceKey, "subscribed");
    this.owner.lookup("service:site-settings").vapid_public_key_bytes = "1|2|3";

    this.permission = "granted";
    sinon.stub(Notification, "permission").get(() => this.permission);
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    this.pushManager = {
      getSubscription: sinon.stub().resolves(null),
      subscribe: sinon.stub().rejects(new Error("offline")),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager: this.pushManager }));
  });

  hooks.afterEach(function () {
    keyValueStore.remove(this.choiceKey);
    keyValueStore.remove(consentPromptDismissedKey);
  });

  test("keeps the push choice but reports it as off without permission", async function (assert) {
    this.permission = "default";
    keyValueStore.setItem(consentPromptDismissedKey, "true");
    const service = this.owner.lookup("service:desktop-notifications");

    await service.restorePush();

    assert.false(service.isEnabledPush);
    assert.false(service.isPushRestorePending);
    assert.true(this.pushManager.subscribe.notCalled);
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "subscribed");
    assert.strictEqual(
      keyValueStore.getItem(consentPromptDismissedKey),
      undefined,
      "the consent banner can show again"
    );
  });

  test("a dismissed consent banner stays dismissed without permission", async function (assert) {
    this.permission = "default";
    keyValueStore.setItem(consentPromptDismissedKey, "false");

    await this.owner.lookup("service:desktop-notifications").restorePush();

    assert.strictEqual(
      keyValueStore.getItem(consentPromptDismissedKey),
      "false"
    );
  });

  test("a failed restore falls back to alerts until push is turned off", async function (assert) {
    sinon.stub(console, "error");
    pretender.post("/push_notifications/unsubscribe", () =>
      response({ success: "OK" })
    );
    const service = this.owner.lookup("service:desktop-notifications");
    assert.true(service.isEnabledPush);
    assert.false(service.isPushRestorePending);

    await service.restorePush();

    assert.false(service.isEnabledPush);
    assert.true(service.isPushRestorePending);

    assert.true(await service.disable());
    assert.false(service.isPushRestorePending);
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "false");
  });

  test("a resumed app checks push again at most once an hour", async function (assert) {
    sinon.stub(console, "error");
    const clock = sinon.useFakeTimers({ now: Date.now(), toFake: ["Date"] });
    const service = this.owner.lookup("service:desktop-notifications");
    await service.restorePush();
    assert.true(service.isPushRestorePending);

    this.pushManager.subscribe.resolves({
      endpoint: "https://push.example.com/new",
      toJSON: () => ({ endpoint: "https://push.example.com/new" }),
    });
    pretender.post("/push_notifications/subscribe", () =>
      response({ success: "OK", registered: true })
    );

    await service.recheckPush();
    assert.true(this.pushManager.subscribe.calledOnce);

    clock.tick(61 * 60 * 1000);
    await service.recheckPush();
    assert.true(this.pushManager.subscribe.calledTwice);
    assert.true(service.isEnabledPush);
  });

  test("a resumed page without a service worker keeps push on", async function (assert) {
    sinon.restore();
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon.stub(navigator.serviceWorker, "controller").get(() => null);
    const service = this.owner.lookup("service:desktop-notifications");

    await service.recheckPush();

    assert.true(service.isEnabledPush);
    assert.false(service.isPushRestorePending, "alerts are not shown twice");
  });

  test("a resumed app does not check push without an opt-in", async function (assert) {
    keyValueStore.setItem(this.choiceKey, "false");
    const service = this.owner.lookup("service:desktop-notifications");

    await service.recheckPush();

    assert.true(this.pushManager.getSubscription.notCalled);
  });

  test("push stays on when turning it off fails", async function (assert) {
    pretender.post("/push_notifications/unsubscribe", () => response(500, {}));
    const service = this.owner.lookup("service:desktop-notifications");
    assert.false(await service.disable());

    assert.strictEqual(service.toasts.activeToasts.length, 1);
    assert.true(service.isEnabledPush);
    assert.strictEqual(keyValueStore.getItem(this.choiceKey), "subscribed");
  });
});
