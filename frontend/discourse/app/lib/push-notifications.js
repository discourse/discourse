import { ajax } from "discourse/lib/ajax";
import { helperContext } from "discourse/lib/helpers";
import KeyValueStore from "discourse/lib/key-value-store";

export const keyValueStore = new KeyValueStore("discourse_push_notifications_");
// A stalled request must release the lock for other tabs.
export const pushRequestOptions = { ignoreUnsent: false, timeout: 30000 };
export const consentPromptDismissedKey = "dismissed-prompt";

export function userSubscriptionKey(user) {
  return `subscribed-${user.get("id")}`;
}

export function pendingRestoreKey(user) {
  return `pending-restore-${user.get("id")}`;
}

export function optInKey(user) {
  return `opt-in-${user.get("id")}`;
}

// The lock covers browser mutations across tabs. The server also checks the opt-in
// ID because requests can outlive the tab that held the lock.
export function withPushLock(callback) {
  return navigator.locks
    ? navigator.locks.request("discourse-push-subscription", callback)
    : callback();
}

function sendSubscriptionToServer(subscription, sendConfirmation) {
  return ajax("/push_notifications/subscribe", {
    ...pushRequestOptions,
    type: "POST",
    data: {
      subscription: subscription.toJSON(),
      send_confirmation: sendConfirmation,
      new_opt_in: sendConfirmation,
    },
  });
}

export function isPushNotificationsSupported() {
  let caps = helperContext().capabilities;
  if (
    !(
      "serviceWorker" in navigator &&
      typeof ServiceWorkerRegistration !== "undefined" &&
      typeof Notification !== "undefined" &&
      "showNotification" in ServiceWorkerRegistration.prototype &&
      "PushManager" in window &&
      !caps.isAppWebview &&
      navigator.serviceWorker.controller &&
      navigator.serviceWorker.controller.state === "activated"
    )
  ) {
    return false;
  }

  return true;
}

export function isPushNotificationsEnabled(user) {
  return (
    user &&
    isPushNotificationsSupported() &&
    keyValueStore.getItem(userSubscriptionKey(user)) === "subscribed"
  );
}

export function isPushRestorePending(user) {
  return (
    isPushNotificationsEnabled(user) &&
    keyValueStore.getItem(pendingRestoreKey(user)) === "true"
  );
}

// Some browsers issue endpoints on the reserved .invalid TLD, which can never
// receive a push and which the server ignores.
function isRevoked(subscription) {
  try {
    const { hostname } = new URL(subscription.endpoint);
    return hostname === "invalid" || hostname.endsWith(".invalid");
  } catch {
    return false;
  }
}

function pushSubscriptionOptions(applicationServerKey) {
  return {
    userVisibleOnly: true,
    applicationServerKey: new Uint8Array(applicationServerKey.split("|")),
  };
}

async function resync(user, subscription) {
  const { opt_in_id: optInId } = await sendSubscriptionToServer(
    subscription,
    false
  );
  if (optInId) {
    keyValueStore.setItem(optInKey(user), optInId);
  } else {
    keyValueStore.remove(optInKey(user));
  }
  keyValueStore.remove(pendingRestoreKey(user));
}

export function register(user, applicationServerKey) {
  if (!isPushNotificationsSupported()) {
    return;
  }
  if (Notification.permission === "denied" || !user) {
    return;
  }

  return navigator.serviceWorker.ready.then(
    async (serviceWorkerRegistration) => {
      const { pushManager } = serviceWorkerRegistration;
      let subscription;

      try {
        subscription = await pushManager.getSubscription();
      } catch (e) {
        // eslint-disable-next-line no-console
        console.error(e);
        // the existing subscription may still deliver
        return true;
      }

      if (keyValueStore.getItem(userSubscriptionKey(user)) !== "subscribed") {
        return true;
      }

      const pendingKey = pendingRestoreKey(user);
      if (subscription && !isRevoked(subscription)) {
        try {
          await resync(user, subscription);
          return true;
        } catch (e) {
          // eslint-disable-next-line no-console
          console.error(e);
          // A failed resync can still deliver unless this browser never finished restoring push.
          return keyValueStore.getItem(pendingKey) !== "true";
        }
      }

      // Other tabs and later boots can see a browser subscription before the server accepts it.
      keyValueStore.setItem(pendingKey, "true");
      try {
        // the browser hands back the same revoked endpoint until it's removed
        await subscription?.unsubscribe();

        subscription = await pushManager.subscribe(
          pushSubscriptionOptions(applicationServerKey)
        );

        // push was turned off while subscribing
        if (keyValueStore.getItem(userSubscriptionKey(user)) !== "subscribed") {
          await subscription.unsubscribe();
          keyValueStore.remove(pendingKey);
          return true;
        }

        if (isRevoked(subscription)) {
          await subscription.unsubscribe();
          return false;
        }

        // the new endpoint delivers nothing until the server knows it
        await resync(user, subscription);
        return true;
      } catch (e) {
        // eslint-disable-next-line no-console
        console.error(e);
        return false;
      }
    }
  );
}

export async function subscribe(callback, applicationServerKey, user) {
  if (!isPushNotificationsSupported()) {
    return;
  }

  try {
    const { pushManager } = await navigator.serviceWorker.ready;
    const subscription = await pushManager.subscribe(
      pushSubscriptionOptions(applicationServerKey)
    );
    if (isRevoked(subscription)) {
      await subscription.unsubscribe();
      return false;
    }

    const { opt_in_id: optInId } = await sendSubscriptionToServer(
      subscription,
      true
    ).catch(async (error) => {
      // The server may have committed the first opt-in before the response was lost.
      if (user && !isPushNotificationsEnabled(user)) {
        await subscription.unsubscribe();
      }
      throw error;
    });
    callback?.(optInId);
    return true;
  } catch (error) {
    // eslint-disable-next-line no-console
    console.error(error);
    return false;
  }
}

export async function getCurrentPushSubscription() {
  if (!("serviceWorker" in navigator) || !("PushManager" in window)) {
    return null;
  }

  try {
    const registration = await navigator.serviceWorker.getRegistration();
    if (!registration) {
      return null;
    }
    const subscription = await registration.pushManager.getSubscription();
    return subscription ? subscription.toJSON() : null;
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
    return null;
  }
}

export async function unsubscribe(
  user,
  callback,
  { currentSession = false, optInId } = {}
) {
  const supported = isPushNotificationsSupported();
  if (!supported && !currentSession) {
    return;
  }

  const storedId = keyValueStore.getItem(optInKey(user));
  if (currentSession) {
    // A renewal can replace the endpoint, but only a new opt-in changes this ID.
    await ajax("/push_notifications/unsubscribe", {
      ...pushRequestOptions,
      type: "POST",
      data: { current_session: true, ...(optInId && { opt_in_id: optInId }) },
    });
  }

  if (supported) {
    try {
      const registration = await navigator.serviceWorker.ready;
      const subscription = await registration.pushManager.getSubscription();
      if (storedId !== keyValueStore.getItem(optInKey(user))) {
        return false;
      }
      if (
        subscription &&
        (await subscription.unsubscribe()) &&
        !currentSession
      ) {
        await ajax("/push_notifications/unsubscribe", {
          ...pushRequestOptions,
          type: "POST",
          data: { subscription: subscription.toJSON() },
        });
      }
    } catch (e) {
      // eslint-disable-next-line no-console
      console.error(e);
    }
  }

  if (storedId !== keyValueStore.getItem(optInKey(user))) {
    return false;
  }
  keyValueStore.remove(optInKey(user));
  keyValueStore.remove(pendingRestoreKey(user));
  keyValueStore.setItem(userSubscriptionKey(user), "");
  callback?.();
  return true;
}
