import { tracked } from "@glimmer/tracking";
import EmberObject from "@ember/object";
import Service from "@ember/service";
import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import PushNotificationSelect from "discourse/components/push-notification-select";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";

class StubDesktopNotifications extends Service {
  @tracked isNotSupported = false;
  @tracked isDeniedPermission = false;
  @tracked isSubscribed = false;

  enable() {
    this.isSubscribed = true;
  }

  disable() {
    this.isSubscribed = false;
    return true;
  }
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

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("none");

    assert.false(this.desktopNotifications.isSubscribed);
    assert.strictEqual(this.model.user_option.push_notification_level, "none");
  });

  test("keeps the level when unsubscribing fails", async function (assert) {
    this.desktopNotifications.isSubscribed = true;
    this.desktopNotifications.disable = () => false;

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("none");

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "all"
    );
    assert.strictEqual(this.model.savedFields, null, "nothing is persisted");
  });

  test("selecting a level subscribes, stores it, and reflects it in the header", async function (assert) {
    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("chat_only");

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

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("chat_only");

    assert.strictEqual(
      selectKit(".push-notification-select").header().value(),
      "chat_only"
    );

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("all");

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

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("all");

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

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("none");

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
    // enable() resolves without actually subscribing (e.g. push service error)
    this.desktopNotifications.enable = () => {};

    await render(
      <template><PushNotificationSelect @model={{this.model}} /></template>
    );

    await selectKit(".push-notification-select").expand();
    await selectKit(".push-notification-select").selectRowByValue("chat_only");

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
  "Integration | Component | push-notification-select | new select controls",
  function (hooks) {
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
      this.siteSettings.enable_new_select_controls = true;
      this.model = EmberObject.create({
        isCurrent: true,
        user_option: EmberObject.create({
          push_notification_level: "all",
          chat_enabled: true,
        }),
        save() {
          return Promise.resolve();
        },
      });
    });

    test("is named by its hidden caption and shows 'none' while unsubscribed", async function (assert) {
      await render(
        <template><PushNotificationSelect @model={{this.model}} /></template>
      );

      assert
        .dom(".push-notification-select")
        .hasAttribute("role", "combobox")
        .hasAria("labelledby", "user-push-notification-level-label");
      assert
        .dom("#user-push-notification-level-label")
        .hasText(i18n("user.desktop_notifications.push_level.title"));
      assert.dSelect(".push-notification-select").hasValue("none");
    });

    test("picking a level subscribes and stores it, and Nothing unsubscribes", async function (assert) {
      await render(
        <template><PushNotificationSelect @model={{this.model}} /></template>
      );
      await dSelect(".push-notification-select").select("chat_only");

      assert.true(this.desktopNotifications.isSubscribed);
      assert.strictEqual(
        this.model.user_option.push_notification_level,
        "chat_only"
      );

      await dSelect(".push-notification-select").select("none");

      assert.false(this.desktopNotifications.isSubscribed);
      assert.strictEqual(
        this.model.user_option.push_notification_level,
        "none"
      );
    });
  }
);
