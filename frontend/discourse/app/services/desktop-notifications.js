import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import Service, { service } from "@ember/service";
import {
  confirmNotification,
  context,
  notificationDetails,
  showWorkerNotification,
} from "discourse/lib/desktop-notifications";
import { disableImplicitInjections } from "discourse/lib/implicit-injections";
import KeyValueStore from "discourse/lib/key-value-store";
import {
  consentPromptDismissedKey,
  isPushNotificationsEnabled,
  isPushNotificationsSupported,
  isPushRestorePending,
  keyValueStore as pushNotificationKeyValueStore,
  optInKey,
  pendingRestoreKey,
  register,
  subscribe as subscribePushNotification,
  unsubscribe as unsubscribePushNotification,
  userSubscriptionKey as pushNotificationUserSubscriptionKey,
  withPushLock,
} from "discourse/lib/push-notifications";
import { isPrimaryTab } from "discourse/lib/utilities";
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

  #optInId;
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
    this.isEnabledPush =
      this.isGrantedPermission && this.#storedPushChoice === SUBSCRIBED;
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
    if (!this.isPushNotificationsPreferred) {
      return this.isEnabledBrowser;
    }

    // Another tab may have changed the choice while we waited for the lock.
    const enabled = this.isEnabledPush;
    const choice = this.#storedPushChoice;
    return choice == null
      ? enabled
      : this.isGrantedPermission &&
          choice === SUBSCRIBED &&
          !isPushRestorePending(this.currentUser);
  }

  get isPushNotificationsPreferred() {
    return (
      (this.site.mobileView ||
        this.siteSettings.enable_desktop_push_notifications) &&
      isPushNotificationsSupported()
    );
  }

  get #storedPushChoice() {
    return this.currentUser
      ? pushNotificationKeyValueStore.getItem(
          pushNotificationUserSubscriptionKey(this.currentUser)
        )
      : null;
  }

  get #permissionLock() {
    return `discourse-notification-permission-${this.currentUser.id}`;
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

    await withPushLock(() => this.#restorePush(user));
  }

  shouldShowBrowserAlerts(user) {
    if (isPushNotificationsEnabled(user)) {
      return this.isGrantedPermission && isPushRestorePending(user);
    }
    return keyValueStore.getItem("notifications-disabled") !== DISABLED;
  }

  async showMobileAlert(data) {
    const user = this.currentUser;
    if (!this.#canShowMobileAlert(user)) {
      return;
    }

    const registration = await navigator.serviceWorker.ready;
    if (!(await isPrimaryTab()) || !this.#canShowMobileAlert(user)) {
      return;
    }

    const { title, options } = notificationDetails(data, this.siteSettings);
    return showWorkerNotification(registration, title, options, data.post_url);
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
    this.isEnabledPush = value;
  }

  async withNotificationChange({ enable }, callback) {
    if (!enable) {
      return withPushLock(async () => {
        // A repeated opt-out can leave the stored choice unchanged. Cancel pending prompts too.
        await navigator.locks?.request(
          this.#permissionLock,
          { steal: true },
          () => {}
        );
        return callback();
      });
    }

    if (this.isGrantedPermission) {
      return withPushLock(callback);
    }

    const user = this.currentUser;
    const choice = this.#storedPushChoice;
    const browserChoice = keyValueStore.getItem("notifications-disabled");
    const optInId = pushNotificationKeyValueStore.getItem(optInKey(user));

    // Ask in the user gesture. Only acquire the mutation lock after permission.
    const prompt = Notification.requestPermission().catch(() => "denied");
    let cancelled = false;
    const apply = async () => {
      if ((await prompt) !== "granted" || cancelled) {
        return false;
      }

      return withPushLock(() => {
        if (
          cancelled ||
          this.isDestroying ||
          user !== this.currentUser ||
          !this.isGrantedPermission ||
          (choice || "") !== (this.#storedPushChoice || "") ||
          browserChoice !== keyValueStore.getItem("notifications-disabled") ||
          optInId !== pushNotificationKeyValueStore.getItem(optInKey(user))
        ) {
          return false;
        }
        if (this.isPushNotificationsPreferred && choice === SUBSCRIBED) {
          pushNotificationKeyValueStore.setItem(
            pendingRestoreKey(user),
            "true"
          );
        }
        return callback();
      });
    };

    if (!navigator.locks) {
      return apply();
    }

    // An opt-out can supersede the answer while it waits behind a busy restore.
    try {
      return await navigator.locks.request(
        this.#permissionLock,
        { mode: "shared" },
        apply
      );
    } catch (error) {
      if (error.name !== "AbortError") {
        throw error;
      }
      cancelled = true;
      return false;
    }
  }

  @action
  async disable() {
    const choice = this.#storedPushChoice;
    // A first opt-in may have reached the server without a local confirmation.
    if (
      this.isPushNotificationsPreferred ||
      (choice == null ? this.isEnabledPush : choice === SUBSCRIBED)
    ) {
      const key = optInKey(this.currentUser);
      const optInId =
        choice == null
          ? this.#optInId
          : pushNotificationKeyValueStore.getItem(key);
      try {
        const removed = await unsubscribePushNotification(
          this.currentUser,
          () => this.setIsEnabledPush(false),
          { currentSession: true, optInId }
        );
        if (!removed) {
          return false;
        }
        this.#optInId = null;
      } catch (error) {
        const xhr = error?.jqXHR;
        if (
          xhr?.status === 409 &&
          xhr.responseJSON &&
          "opt_in_id" in xhr.responseJSON
        ) {
          // Only a fresh user action may opt out of this newer registration.
          const currentId = xhr.responseJSON.opt_in_id;
          if (choice == null) {
            this.#optInId = currentId;
          } else if (pushNotificationKeyValueStore.getItem(key) === optInId) {
            if (currentId) {
              pushNotificationKeyValueStore.setItem(key, currentId);
            } else {
              pushNotificationKeyValueStore.remove(key);
            }
          }
        }
        this.toasts.error({
          duration: "short",
          data: { message: i18n("user.desktop_notifications.disable_failed") },
        });
        return false;
      }
    }
    this.setIsEnabledBrowser(false);
    return true;
  }

  @action
  async enable() {
    if (!this.isGrantedPermission) {
      return false;
    }

    if (this.isPushNotificationsPreferred) {
      const subscribed = await subscribePushNotification(
        (optInId) => {
          this.#optInId = optInId;
          if (optInId) {
            pushNotificationKeyValueStore.setItem(
              optInKey(this.currentUser),
              optInId
            );
          }
          this.setIsEnabledPush(true);
        },
        this.siteSettings.vapid_public_key_bytes,
        this.isSubscribed ? null : this.currentUser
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
      confirmNotification(this.siteSettings);
      this.setIsEnabledBrowser(true);
      return true;
    }
  }

  #canShowMobileAlert(user) {
    return (
      user &&
      user === this.currentUser &&
      !document.hidden &&
      this.isGrantedPermission &&
      !user.isInDoNotDisturb() &&
      isPushRestorePending(user)
    );
  }

  async #restorePush(user) {
    if (!isPushNotificationsEnabled(user)) {
      if (!user.isInDoNotDisturb()) {
        await unsubscribePushNotification(user);
      }
      return;
    }

    if (this.isGrantedPermission) {
      await register(user, this.siteSettings.vapid_public_key_bytes);
    } else if (
      pushNotificationKeyValueStore.getItem(consentPromptDismissedKey) ===
      "true"
    ) {
      pushNotificationKeyValueStore.remove(consentPromptDismissedKey);
    }
  }
}
