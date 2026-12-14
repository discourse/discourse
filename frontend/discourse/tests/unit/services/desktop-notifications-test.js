import { settled, waitUntil } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import {
  context,
  showDesktopNotification,
} from "discourse/lib/desktop-notifications";
import { setupURL } from "discourse/lib/get-url";
import KeyValueStore from "discourse/lib/key-value-store";
import {
  keyValueStore,
  optInKey,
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
    keyValueStore.remove(optInKey(this.user));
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

  test("a queued change of level needs to re-enable push after another tab opts out", function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const service = this.owner.lookup("service:desktop-notifications");
    service.siteSettings.enable_desktop_push_notifications = true;

    assert.true(service.isSubscribed, "this tab starts subscribed");
    keyValueStore.setItem(userSubscriptionKey(this.user), "false");
    assert.false(
      service.isSubscribed,
      "the other tab's opt-out takes precedence"
    );
  });

  for (const [scenario, hasStorage] of [
    ["without local storage", false],
    ["after another tab restores an expired registration without an ID", true],
  ]) {
    test(`push can be disabled ${scenario}`, async function (assert) {
      sinon.stub(Notification, "permission").get(() => "granted");
      sinon
        .stub(navigator.serviceWorker, "controller")
        .get(() => ({ state: "activated" }));
      if (!hasStorage) {
        sinon.stub(keyValueStore, "setItem");
        sinon.stub(keyValueStore, "getItem").returns(null);
      }
      const subscription = {
        toJSON: () => ({ endpoint: "existing" }),
        unsubscribe: sinon.stub().resolves(true),
      };
      const pushManager = {
        subscribe: sinon.stub().resolves(subscription),
        getSubscription: sinon.stub().resolves(subscription),
      };
      sinon
        .stub(navigator.serviceWorker, "ready")
        .get(() => Promise.resolve({ pushManager }));
      const service = this.owner.lookup("service:desktop-notifications");
      service.siteSettings.enable_desktop_push_notifications = true;
      service.siteSettings.vapid_public_key_bytes = "1|2|3";
      pretender.post("/push_notifications/subscribe", (request) => {
        assert.strictEqual(
          parsePostData(request.requestBody).new_opt_in,
          "true",
          "explicit enable starts a new opt-in"
        );
        return response({ success: "OK", opt_in_id: "confirmed" });
      });
      pretender.post("/push_notifications/unsubscribe", (request) => {
        assert.strictEqual(
          parsePostData(request.requestBody).opt_in_id,
          hasStorage ? undefined : "confirmed",
          "opt-out targets the confirmed registration"
        );
        return response(204);
      });
      assert.true(await service.enable(), "enable succeeds");
      assert.true(service.isSubscribed, "push is enabled");
      assert.strictEqual(
        keyValueStore.getItem(optInKey(this.user)),
        hasStorage ? "confirmed" : null,
        "the ID is shared when storage is available"
      );
      keyValueStore.remove(optInKey(this.user));
      assert.true(await service.disable(), "disable succeeds");
      assert.true(
        subscription.unsubscribe.calledOnce,
        "browser cleanup completes"
      );
    });
  }

  test("a failed opt-out leaves the subscription and preferences available for retry", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const subscription = { unsubscribe: sinon.stub().resolves(true) };
    const pushManager = {
      getSubscription: sinon.stub().resolves(subscription),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    const service = this.owner.lookup("service:desktop-notifications");
    service.setIsEnabledBrowser(true);
    pretender.post("/push_notifications/unsubscribe", () => response(503, {}));

    assert.false(
      await service.disable(),
      "the server did not confirm the opt-out"
    );
    assert.strictEqual(
      service.toasts.activeToasts.length,
      1,
      "the failure is visible"
    );
    assert.true(service.isEnabledPush, "the toggle stays on");
    assert.true(
      service.isEnabledBrowser,
      "the browser preference is preserved"
    );
    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.user)),
      "subscribed",
      "boot keeps the last confirmed choice"
    );
    assert.true(
      subscription.unsubscribe.notCalled,
      "the browser can still deliver"
    );

    pretender.post("/push_notifications/unsubscribe", () => response(204));
    assert.true(await service.disable(), "retry succeeds");
    assert.true(
      subscription.unsubscribe.calledOnce,
      "only the confirmed opt-out removes the subscription"
    );
    assert.false(service.isEnabledPush, "the toggle turns off");
  });

  for (const priorId of [undefined, "previous"]) {
    test(`a conflict refreshes a ${priorId ? "stale" : "missing"} ID for an explicit retry`, async function (assert) {
      sinon.stub(Notification, "permission").get(() => "granted");
      sinon
        .stub(navigator.serviceWorker, "controller")
        .get(() => ({ state: "activated" }));
      const subscription = { unsubscribe: sinon.stub().resolves(true) };
      const pushManager = {
        getSubscription: sinon.stub().resolves(subscription),
      };
      sinon
        .stub(navigator.serviceWorker, "ready")
        .get(() => Promise.resolve({ pushManager }));
      const service = this.owner.lookup("service:desktop-notifications");
      service.siteSettings.enable_desktop_push_notifications = true;
      if (priorId) {
        keyValueStore.setItem(optInKey(this.user), priorId);
      } else {
        keyValueStore.remove(userSubscriptionKey(this.user));
      }
      const attempts = [];
      pretender.post("/push_notifications/unsubscribe", (request) => {
        attempts.push(parsePostData(request.requestBody).opt_in_id);
        return attempts.length === 1
          ? response(409, { opt_in_id: "current" })
          : response(204);
      });

      assert.false(await service.disable(), "conflict leaves push on");
      assert.deepEqual(attempts, [priorId], "no automatic retry");
      assert.true(
        subscription.unsubscribe.notCalled,
        "browser registration survives"
      );
      assert.true(await service.disable(), "a new opt-out succeeds");
      assert.deepEqual(
        attempts,
        [priorId, "current"],
        "retry uses the confirmed ID"
      );
      assert.true(
        subscription.unsubscribe.calledOnce,
        "the current browser endpoint is removed"
      );
    });
  }

  for (const previouslySubscribed of [false, true]) {
    test(`lost enable response with a ${previouslySubscribed ? "confirmed" : "first"} opt-in`, async function (assert) {
      if (!previouslySubscribed) {
        keyValueStore.remove(userSubscriptionKey(this.user));
      }
      sinon.stub(Notification, "permission").get(() => "granted");
      sinon
        .stub(navigator.serviceWorker, "controller")
        .get(() => ({ state: "activated" }));
      const subscription = {
        toJSON: () => ({ endpoint: "live" }),
        unsubscribe: sinon.stub().resolves(true),
      };
      const pushManager = { subscribe: sinon.stub().resolves(subscription) };
      sinon
        .stub(navigator.serviceWorker, "ready")
        .get(() => Promise.resolve({ pushManager }));
      const service = this.owner.lookup("service:desktop-notifications");
      service.siteSettings.enable_desktop_push_notifications = true;
      service.siteSettings.vapid_public_key_bytes = "1|2|3";
      sinon.stub(console, "error");
      pretender.post("/push_notifications/subscribe", () => response(502, {}));

      assert.false(await service.enable(), "the server response was lost");
      assert.strictEqual(
        service.isSubscribed,
        previouslySubscribed,
        "the last confirmed choice survives"
      );
      assert.strictEqual(
        subscription.unsubscribe.calledOnce,
        !previouslySubscribed,
        "only an unconfirmed first registration is revoked"
      );
    });
  }

  test("worker fallback separates the site prefix from the click route", async function (assert) {
    setupURL(null, "https://example.com/forum", "/forum");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const showNotification = sinon.stub().resolves();
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ showNotification }));
    sinon
      .stub(window, "Notification")
      .throws(new TypeError("Illegal constructor"));
    const appEvents = this.owner.lookup("service:app-events");
    keyValueStore.remove(userSubscriptionKey(this.user));
    await showDesktopNotification(
      "Private",
      {},
      "/forum/t/999",
      appEvents,
      this.user
    );
    assert.true(
      showNotification.notCalled,
      "permission alone never enables persistent alerts"
    );
    keyValueStore.setItem(userSubscriptionKey(this.user), "subscribed");
    keyValueStore.setItem(pendingRestoreKey(this.user), "true");
    const otherUser = { get: () => -1 };
    await showDesktopNotification(
      "Private",
      {},
      "/forum/t/999",
      appEvents,
      otherUser
    );
    assert.true(
      showNotification.notCalled,
      "another account cannot inherit the worker fallback"
    );
    await showDesktopNotification(
      "Mention",
      { body: "Hello" },
      "/forum/t/123",
      appEvents,
      this.user
    );
    assert.true(
      showNotification.calledOnceWith(
        "Mention",
        sinon.match({
          body: "Hello",
          data: { url: "/t/123", baseUrl: "https://example.com/forum" },
        })
      ),
      "worker clicks open the post"
    );
  });

  test("a delayed opt-out response cannot clear a newer opt-in", async function (assert) {
    sinon.stub(Notification, "permission").get(() => "granted");
    sinon
      .stub(navigator.serviceWorker, "controller")
      .get(() => ({ state: "activated" }));
    const subscription = { unsubscribe: sinon.stub().resolves(true) };
    const pushManager = {
      getSubscription: sinon.stub().resolves(subscription),
    };
    sinon
      .stub(navigator.serviceWorker, "ready")
      .get(() => Promise.resolve({ pushManager }));
    const service = this.owner.lookup("service:desktop-notifications");
    pretender.post("/push_notifications/unsubscribe", () => {
      keyValueStore.setItem(optInKey(this.user), "newer");
      return response(204);
    });
    assert.false(await service.disable(), "the newer choice wins");
    assert.true(
      subscription.unsubscribe.notCalled,
      "the new subscription survives"
    );
    assert.strictEqual(
      keyValueStore.getItem(userSubscriptionKey(this.user)),
      "subscribed",
      "push stays enabled"
    );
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
