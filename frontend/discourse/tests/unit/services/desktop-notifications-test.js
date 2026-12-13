import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { context } from "discourse/lib/desktop-notifications";
import KeyValueStore from "discourse/lib/key-value-store";
import {
  keyValueStore,
  pendingRestoreKey,
  register,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";

module("Unit | Service | desktop-notifications", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.user = logIn(this.owner);
    keyValueStore.setItem(userSubscriptionKey(this.user), "subscribed");
  });

  hooks.afterEach(function () {
    keyValueStore.remove(pendingRestoreKey(this.user));
    keyValueStore.remove(userSubscriptionKey(this.user));
  });

  test("routes push clicks after permission is granted without reloading", async function (assert) {
    let permission = "default";
    sinon.stub(Notification, "permission").get(() => permission);
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const pushManager = {
      subscribe: sinon
        .stub()
        .resolves({ toJSON: () => ({ endpoint: "restored" }) }),
      getSubscription: sinon.stub(),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    pretender.post("/push_notifications/subscribe", () =>
      response({ success: "OK" })
    );
    const service = this.owner.lookup("service:desktop-notifications");
    service.siteSettings.enable_desktop_push_notifications = true;
    service.siteSettings.vapid_public_key_bytes = "1|2|3";
    const transition = sinon.stub(service.router, "transitionTo");

    await service.initializePush();
    assert.true(
      pushManager.getSubscription.notCalled,
      "recovery waits for permission"
    );
    permission = "granted";
    assert.true(await service.enable(), "push is enabled in the same tab");
    navigator.serviceWorker.dispatchEvent(
      new MessageEvent("message", { data: { url: "/t/123" } })
    );

    assert.true(
      transition.calledOnceWithExactly("/t/123"),
      "the open tab navigates to the notification"
    );
  });

  test("a failed resync does not duplicate alerts for a live subscription", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const subscription = { toJSON: () => ({ endpoint: "existing" }) };
    const pushManager = {
      getSubscription: sinon.stub().resolves(subscription),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    sinon.stub(console, "error");
    pretender.post("/push_notifications/subscribe", () => response(500, {}));
    const service = this.owner.lookup("service:desktop-notifications");

    await service.initializePush();

    assert.false(
      service.shouldShowBrowserAlerts(this.user),
      "the existing subscription may still deliver"
    );
  });

  test("a failed restore follows the current user across tabs", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const pushManager = {
      getSubscription: sinon.stub().resolves(null),
      subscribe: sinon.stub().rejects(new Error("offline")),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    sinon.stub(console, "error");
    const service = this.owner.lookup("service:desktop-notifications");
    service.siteSettings.vapid_public_key_bytes = "1|2|3";
    service.setIsEnabledBrowser(false);
    const otherTab = this.owner
      .factoryFor("service:desktop-notifications")
      .create();
    const browserStore = new KeyValueStore(context);
    try {
      await service.initializePush();

      assert.true(
        service.shouldShowBrowserAlerts(this.user),
        "the current tab can show fallback alerts"
      );
      assert.true(
        otherTab.shouldShowBrowserAlerts(this.user),
        "the previously open tab can show alerts when it regains focus"
      );
      assert.strictEqual(
        browserStore.getItem("notifications-disabled"),
        "disabled",
        "the shared browser preference is preserved"
      );
      const otherUser = { get: () => -1, isInDoNotDisturb: () => false };
      assert.false(
        service.shouldShowBrowserAlerts(otherUser),
        "another user keeps the saved browser preference"
      );

      keyValueStore.remove(userSubscriptionKey(this.user));
      assert.false(
        service.shouldShowBrowserAlerts(this.user),
        "opting out ends the fallback"
      );
      keyValueStore.setItem(userSubscriptionKey(this.user), "subscribed");
      assert.true(
        service.shouldShowBrowserAlerts(this.user),
        "the restore is still pending"
      );

      pushManager.getSubscription.resolves({
        toJSON: () => ({ endpoint: "restored" }),
      });
      pretender.post("/push_notifications/subscribe", () =>
        response({ success: "OK" })
      );
      await register(this.user, "1|2|3");
      assert.false(
        service.shouldShowBrowserAlerts(this.user),
        "a successful registration in another tab ends the fallback"
      );
      assert.false(
        otherTab.shouldShowBrowserAlerts(this.user),
        "recovery clears fallback in both tabs"
      );
    } finally {
      otherTab.destroy();
      browserStore.remove("notifications-disabled");
    }
  });

  test("opting out invalidates pending renewal without a browser subscription", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const pushManager = { getSubscription: sinon.stub().resolves(null) };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    const requests = [];
    pretender.post("/push_notifications/unsubscribe", (request) => {
      requests.push(parsePostData(request.requestBody));
      return response(204);
    });
    const service = this.owner.lookup("service:desktop-notifications");

    await service.disable();
    await settled();

    assert.deepEqual(
      requests,
      [{ current_session: "true" }],
      "opt-out reaches the server during rotation"
    );
    assert.false(service.isEnabledPush, "push stays off");
  });

  test("a dropped subscription recovers even when the tab opens during Do Not Disturb", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const pushManager = {
      getSubscription: sinon.stub().resolves(null),
      subscribe: sinon
        .stub()
        .resolves({ toJSON: () => ({ endpoint: "restored" }) }),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    const registrations = [];
    pretender.post("/push_notifications/subscribe", (request) => {
      registrations.push(
        parsePostData(request.requestBody).subscription.endpoint
      );
      return response({ success: "OK" });
    });
    const service = this.owner.lookup("service:desktop-notifications");
    service.siteSettings.vapid_public_key_bytes = "1|2|3";
    this.user.updateDoNotDisturbStatus(
      new Date(Date.now() + 60000).toISOString()
    );
    try {
      await service.initializePush();
      assert.true(
        this.user.isInDoNotDisturb(),
        "recovery keeps Do Not Disturb active"
      );
    } finally {
      this.user.updateDoNotDisturbStatus(null);
    }
    assert.deepEqual(
      registrations,
      ["restored"],
      "push is registered by the time alerts resume"
    );
    assert.false(
      service.shouldShowBrowserAlerts(this.user),
      "restored push handles delivery"
    );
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
    keyValueStore.setItem(pendingRestoreKey(this.user), "true");
    await service.disable();

    assert.strictEqual(
      keyValueStore.getItem(pendingRestoreKey(this.user)),
      undefined,
      "disabling push clears the pending restore"
    );

    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.user)),
      "false"
    );

    await waitUntil(() => subscription.unsubscribe.called);
    await settled();
  });
});
