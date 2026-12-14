import { tracked } from "@glimmer/tracking";
import EmberObject from "@ember/object";
import Service from "@ember/service";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import PushNotificationSelect from "discourse/components/push-notification-select";
import {
  keyValueStore,
  optInKey,
  pendingRestoreKey,
  userSubscriptionKey,
  withPushLock,
} from "discourse/lib/push-notifications";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";

class StubDesktopNotifications extends Service {
  @tracked isNotSupported = false;
  @tracked isDeniedPermission = false;
  @tracked isSubscribed = false;

  enable() {
    this.isSubscribed = true;
    return true;
  }

  disable() {
    this.isSubscribed = false;
    return true;
  }
}

async function choose(level) {
  const select = selectKit(".push-notification-select");
  await select.expand();
  await select.selectRowByValue(level);
  // SelectKit does not wait for the cross-tab lock.
  await withPushLock(() => {});
}

module("Integration | Component | push-notification-select", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.owner.register(
      "service:desktop-notifications",
      StubDesktopNotifications
    );
    this.desktopNotifications = this.owner.lookup(
      "service:desktop-notifications"
    );
    this.siteSettings.chat_enabled = true;
    this.model = EmberObject.create({
      isCurrent: true,
      savedFields: null,
      user_option: EmberObject.create({
        push_notification_level: "all",
        chat_enabled: true,
      }),
      save(fields) {
        this.savedFields = fields;
        return Promise.resolve();
      },
    });
  });

  test("shows 'none' while the device is not subscribed", async function (assert) {
    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "none"
    );
  });

  test("reflects the stored level while subscribed", async function (assert) {
    this.desktopNotifications.isSubscribed = true;
    this.model.user_option.set("push_notification_level", "chat_only");

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "chat_only"
    );
  });

  test("hides the chat option when chat is disabled for the user", async function (assert) {
    this.model.user_option.set("chat_enabled", false);

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await selectKit(".push-notification-select").expand();

    assert.deepEqual(
      selectKit(".push-notification-select")
        .displayedContent()
        .map((r) => r.id),
      ["none", "all"]
    );
  });

  test("selecting 'Nothing' unsubscribes and stores none", async function (assert) {
    this.desktopNotifications.isSubscribed = true;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("none");

    assert.false(this.desktopNotifications.isSubscribed);
    assert.strictEqual(this.model.user_option.push_notification_level, "none");
  });

  test("an unsuccessful opt-out does not save none", async function (assert) {
    this.desktopNotifications.isSubscribed = true;
    this.desktopNotifications.disable = () => false;
    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );
    await choose("none");
    assert.strictEqual(
      this.model.savedFields,
      null,
      "the stored preference is untouched"
    );
    assert.strictEqual(
      this.model.user_option.push_notification_level,
      "all",
      "the previous level remains selected"
    );
  });

  test("selecting a level subscribes, stores it, and reflects it in the header", async function (assert) {
    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("chat_only");

    assert.true(this.desktopNotifications.isSubscribed);
    assert.strictEqual(
      this.model.user_option.push_notification_level,
      "chat_only"
    );
    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "chat_only"
    );
  });

  test("switching between levels while subscribed updates the header", async function (assert) {
    this.desktopNotifications.isSubscribed = true;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("chat_only");

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "chat_only"
    );

    await choose("all");

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "all"
    );
  });

  test("stores another user's level without touching the device subscription", async function (assert) {
    this.model.set("isCurrent", false);
    this.model.user_option.set("push_notification_level", "none");
    this.desktopNotifications.isNotSupported = true;
    this.desktopNotifications.isDeniedPermission = true;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("all");

    assert.false(
      this.desktopNotifications.isSubscribed,
      "the viewer's device is not subscribed"
    );
    assert.strictEqual(
      this.model.user_option.push_notification_level,
      "all",
      "the level is stored for the other user"
    );
    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "all",
      "the header reflects the other user's level"
    );
  });

  test("stores 'none' for another user without unsubscribing the viewer's device", async function (assert) {
    this.model.set("isCurrent", false);
    this.desktopNotifications.isSubscribed = true;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("none");

    assert.true(
      this.desktopNotifications.isSubscribed,
      "the viewer's device stays subscribed"
    );
    assert.strictEqual(
      this.model.user_option.push_notification_level,
      "none",
      "the level is stored for the other user"
    );
  });

  test("reverts to 'none' when the device can't subscribe", async function (assert) {
    this.desktopNotifications.enable = () => false;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await choose("chat_only");

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "none",
      "the combobox reverts to none when the subscription can't complete"
    );
    assert.strictEqual(
      this.model.savedFields,
      null,
      "nothing is persisted when the subscription can't complete"
    );
  });
});

module(
  "Integration | Component | PushNotificationSelect | recovery",
  function (hooks) {
    setupRenderingTest(hooks);
    hooks.beforeEach(function () {
      this.user = logIn(this.owner);
      this.siteSettings.enable_desktop_push_notifications = true;
      this.siteSettings.vapid_public_key_bytes = "1|2|3";
      this.siteSettings.chat_enabled = true;
      this.permission = "default";
      sinon.stub(Notification, "permission").get(() => this.permission);
      sinon
        .stub(navigator.serviceWorker, "controller")
        .get(() => ({ state: "activated" }));
      this.subscription = {
        toJSON: () => ({ endpoint: "replacement" }),
        unsubscribe: sinon.stub().resolves(true),
      };
      const pushManager = {
        subscribe: async () => {
          this.permission = "granted";
          return this.subscription;
        },
        getSubscription: async () => this.subscription,
      };
      sinon
        .stub(navigator.serviceWorker, "ready")
        .get(() => Promise.resolve({ pushManager }));
      sinon.stub(console, "error");
      this.model = EmberObject.create({
        isCurrent: true,
        user_option: EmberObject.create({
          push_notification_level: "none",
          chat_enabled: true,
        }),
        save: sinon.stub().resolves(),
      });
      pretender.post("/push_notifications/subscribe", () => response(502, {}));
    });

    hooks.afterEach(function () {
      keyValueStore.remove(userSubscriptionKey(this.user));
      keyValueStore.remove(pendingRestoreKey(this.user));
      keyValueStore.remove(optInKey(this.user));
    });

    test("re-granting permission still requires a successful replacement registration", async function (assert) {
      keyValueStore.setItem(userSubscriptionKey(this.user), "subscribed");
      pretender.post("/push_notifications/subscribe", () => {
        assert.strictEqual(
          keyValueStore.getItem(pendingRestoreKey(this.user)),
          "true",
          "the replacement is pending before the server responds"
        );
        return response(502, {});
      });
      await render(
        <template><PushNotificationSelect @model={{this.model}} /></template>
      );
      await choose("chat_only");
      const service = this.owner.lookup("service:desktop-notifications");
      assert.true(this.model.save.notCalled, "the failed change is not saved");
      assert.true(
        service.shouldShowBrowserAlerts(this.user),
        "fallback is active"
      );
      assert.strictEqual(
        selectKit(".push-notification-select").header().value(),
        "none",
        "the failed level is not selected"
      );
      pretender.post("/push_notifications/subscribe", () =>
        response({ success: "OK", opt_in_id: "confirmed" })
      );
      await choose("chat_only");
      assert.true(
        this.model.save.calledOnce,
        "explicit retry saves the level once"
      );
      assert.false(
        service.shouldShowBrowserAlerts(this.user),
        "the confirmed retry ends fallback"
      );
    });

    test("Nothing can revoke an unconfirmed first registration after browser cleanup fails", async function (assert) {
      this.subscription.unsubscribe.onFirstCall().rejects(new Error("offline"));
      const attempts = [];
      pretender.post("/push_notifications/unsubscribe", (request) => {
        const id = parsePostData(request.requestBody).opt_in_id;
        attempts.push(id);
        return id === "lost"
          ? response(204)
          : response(409, { opt_in_id: "lost" });
      });
      await render(
        <template><PushNotificationSelect @model={{this.model}} /></template>
      );
      await choose("all");
      assert.true(
        this.subscription.unsubscribe.calledOnce,
        "initial cleanup was attempted"
      );
      await choose("none");
      assert.deepEqual(
        attempts,
        [undefined],
        "unknown opt-in requires a fresh action"
      );
      assert.true(this.model.save.notCalled, "no preference saved on conflict");
      await choose("none");
      assert.deepEqual(
        attempts,
        [undefined, "lost"],
        "explicit retry targets the server registration"
      );
      assert.true(
        this.subscription.unsubscribe.calledTwice,
        "browser cleanup retried"
      );
      assert.true(
        this.model.save.calledOnce,
        "only the confirmed opt-out is saved"
      );
    });
  }
);
