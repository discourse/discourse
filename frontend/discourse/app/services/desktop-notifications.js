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
  hasPushChoice,
  isPushNotificationsEnabled,
  isPushNotificationsSupported,
  keyValueStore as pushNotificationKeyValueStore,
  register as registerPushNotifications,
  subscribe as subscribePushNotification,
  unsubscribe as unsubscribePushNotification,
  userSubscriptionKey as pushNotificationUserSubscriptionKey,
} from "discourse/lib/push-notifications";
import { i18n } from "discourse-i18n";

const keyValueStore = new KeyValueStore(context);
const DISABLED = "disabled";
const ENABLED = "enabled";
const SUBSCRIBED = "subscribed";
const PUSH_CHECK_INTERVAL = 60 * 60 * 1000;

@disableImplicitInjections
export default class DesktopNotificationsService extends Service {
  @service currentUser;
  @service site;
  @service siteSettings;
  @service toasts;

  @tracked isEnabledBrowser = false;
  @tracked isEnabledPush = false;

  #lastPushCheck = 0;

  constructor() {
    super(...arguments);

    this.isEnabledBrowser = this.isGrantedPermission
      ? keyValueStore.getItem("notifications-disabled") === ENABLED
      : false;
    this.isEnabledPush = this.isGrantedPermission && this.#hasPushChoice;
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

  // Push was chosen but could not be restored, so this tab alerts in its place.
  get isPushRestorePending() {
    return (
      this.isGrantedPermission && this.#hasPushChoice && !this.isEnabledPush
    );
  }

  get #hasPushChoice() {
    return !!this.currentUser && hasPushChoice(this.currentUser);
  }

  // Installed apps can be resumed for days without loading the page again.
  async recheckPush() {
    if (
      isPushNotificationsEnabled(this.currentUser) &&
      Date.now() - this.#lastPushCheck > PUSH_CHECK_INTERVAL
    ) {
      await this.restorePush();
    }
  }

  async restorePush() {
    this.#lastPushCheck = Date.now();

    if (this.isGrantedPermission) {
      const registered = await registerPushNotifications(
        this.currentUser,
        this.siteSettings.vapid_public_key_bytes
      );
      // push may have been turned off meanwhile
      this.isEnabledPush = registered && this.#hasPushChoice;
    } else if (
      pushNotificationKeyValueStore.getItem(consentPromptDismissedKey) ===
      "true"
    ) {
      // The banner stores this when enabling, and "false" when dismissed.
      pushNotificationKeyValueStore.remove(consentPromptDismissedKey);
    }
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

    this.isEnabledPush = value;
  }

  @action
  async disable() {
    if (this.isPushNotificationsPreferred || this.#hasPushChoice) {
      try {
        await unsubscribePushNotification(
          this.currentUser,
          () => this.setIsEnabledPush(false),
          { optOut: true }
        );
      } catch {
        this.toasts.error({
          duration: "short",
          data: { message: i18n("user.desktop_notifications.disable_failed") },
        });
        return false;
      }
    }
    if (this.isEnabledBrowser) {
      this.setIsEnabledBrowser(false);
    }

    return true;
  }

  @action
  async enable() {
    if (this.isPushNotificationsPreferred) {
      const subscribed = await subscribePushNotification(
        () => this.setIsEnabledPush(true),
        this.siteSettings.vapid_public_key_bytes,
        this.currentUser
      );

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
