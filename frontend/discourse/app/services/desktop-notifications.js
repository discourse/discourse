import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service, { service } from "@ember/service";
import {
  confirmNotification,
  context,
} from "discourse/lib/desktop-notifications";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import KeyValueStore from "discourse/lib/key-value-store";
import {
  consentPromptDismissedKey,
  isPushNotificationsEnabled,
  isPushNotificationsSupported,
  keyValueStore as pushNotificationKeyValueStore,
  pendingRestoreKey,
  register,
  subscribe as subscribePushNotification,
  unsubscribe as unsubscribePushNotification,
  userSubscriptionKey as pushNotificationUserSubscriptionKey,
} from "discourse/lib/push-notifications";
import { i18n } from "discourse-i18n";

const keyValueStore = new KeyValueStore(context);
const DISABLED = "disabled";
const ENABLED = "enabled";
const SUBSCRIBED = "subscribed";

@disableImplicitInjections
export default class DesktopNotificationsService extends Service {
  @service appEvents;
  @service currentUser;
  @service router;
  @service site;
  @service siteSettings;
  @service toasts;

  @tracked isEnabledBrowser = false;
  @tracked isEnabledPush = false;

  #fallbackUser;
  #workerEvents = new AbortController();

  #onWorkerMessage = (event) => {
    if (event.data?.url) {
      this.router.transitionTo(event.data.url);
      this.appEvents.trigger("push-notification-opened", {
        url: event.data.url,
      });
    }
  };

  constructor() {
    super(...arguments);

    this.isEnabledBrowser = this.isGrantedPermission
      ? keyValueStore.getItem("notifications-disabled") === ENABLED
      : false;
    this.isEnabledPush = this.isGrantedPermission && this.#hasStoredPushChoice;
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.#workerEvents.abort();
  }

  get isNotSupported() {
    return typeof window.Notification === "undefined";
  }

  get notificationsPermission() {
    return this.isNotSupported ? "" : Notification.permission;
  }

  get isDeniedPermission() {
    if (this.isNotSupported) {
      return false;
    }

    return this.notificationsPermission === "denied";
  }

  get isGrantedPermission() {
    if (this.isNotSupported) {
      return false;
    }

    return this.notificationsPermission === "granted";
  }

  get isEnabled() {
    return this.isEnabledPush || this.isEnabledBrowser;
  }

  get isSubscribed() {
    if (!this.isEnabled) {
      return false;
    }

    return this.isPushNotificationsPreferred
      ? this.isEnabledPush
      : this.isEnabledBrowser;
  }

  get isPushNotificationsPreferred() {
    return (
      (this.site.mobileView ||
        this.siteSettings.enable_desktop_push_notifications) &&
      isPushNotificationsSupported()
    );
  }

  get #hasStoredPushChoice() {
    return this.currentUser
      ? pushNotificationKeyValueStore.getItem(
          pushNotificationUserSubscriptionKey(this.currentUser)
        ) === SUBSCRIBED
      : false;
  }

  async initializePush() {
    const user = this.currentUser;
    navigator.serviceWorker?.addEventListener(
      "message",
      this.#onWorkerMessage,
      {
        signal: this.#workerEvents.signal,
      }
    );

    this.#fallbackUser = null;
    if (!isPushNotificationsEnabled(user)) {
      if (!user.isInDoNotDisturb()) {
        await unsubscribePushNotification(user);
      }
      return;
    }

    if (this.isGrantedPermission) {
      if (
        (await register(user, this.siteSettings.vapid_public_key_bytes)) ===
        false
      ) {
        this.#fallbackUser = user;
      }
    } else if (
      pushNotificationKeyValueStore.getItem(consentPromptDismissedKey) ===
      "true"
    ) {
      pushNotificationKeyValueStore.remove(consentPromptDismissedKey);
    }
  }

  shouldShowBrowserAlerts(user) {
    if (isPushNotificationsEnabled(user)) {
      return (
        this.#fallbackUser === user &&
        pushNotificationKeyValueStore.getItem(pendingRestoreKey(user)) ===
          "true"
      );
    }
    return keyValueStore.getItem("notifications-disabled") !== DISABLED;
  }

  setIsEnabledBrowser(value) {
    const status = value ? ENABLED : DISABLED;
    keyValueStore.setItem("notifications-disabled", status);
    this.isEnabledBrowser = value;
  }

  setIsEnabledPush(value) {
    const user = this.currentUser;
    const status = value ? SUBSCRIBED : value;

    if (!user) {
      return false;
    }

    pushNotificationKeyValueStore.setItem(
      pushNotificationUserSubscriptionKey(user),
      status
    );

    pushNotificationKeyValueStore.remove(pendingRestoreKey(user));
    this.#fallbackUser = null;
    this.isEnabledPush = value;
  }

  @action
  async disable() {
    this.setIsEnabledBrowser(false);
    // the stored choice outlives a lost permission and would bring push back
    if (this.isEnabledPush || this.#hasStoredPushChoice) {
      await unsubscribePushNotification(this.currentUser, () => {
        this.setIsEnabledPush(false);
      });
    }

    return true;
  }

  @action
  async enable() {
    if (this.isPushNotificationsPreferred) {
      const subscribed = await subscribePushNotification(() => {
        this.setIsEnabledPush(true);
      }, this.siteSettings.vapid_public_key_bytes);

      if (!subscribed) {
        this.toasts.error({
          duration: "short",
          data: {
            message: i18n("user.desktop_notifications.enable_failed"),
          },
        });
      }

      return subscribed;
    } else {
      await Notification.requestPermission((permission) => {
        confirmNotification(this.siteSettings);
        if (permission === "granted") {
          this.setIsEnabledBrowser(true);
          return true;
        } else {
          return false;
        }
      });
    }
  }
}
