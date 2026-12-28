import { ajax } from "discourse/lib/ajax";
import { helperContext } from "discourse/lib/helpers";
import KeyValueStore from "discourse/lib/key-value-store";

export const keyValueStore = new KeyValueStore("discourse_push_notifications_");
export const consentPromptDismissedKey = "dismissed-prompt";

export function userSubscriptionKey(user) {
  return `subscribed-${user.get("id")}`;
}

// Set when a login ends, until the server accepts a subscription again.
const reuseKey = "reuse-subscription";
export const subscriptionOwnerKey = "subscription-owner";

const LOCK_TIMEOUT = 60000;
// Settle when the request never reaches the server, instead of hanging.
const requestOptions = { type: "POST", ignoreUnsent: false, timeout: 30000 };

async function sendSubscriptionToServer(subscription, options) {
  const { registered } = await ajax("/push_notifications/subscribe", {
    ...requestOptions,
    data: { subscription: subscription.toJSON(), ...options },
  });
  if (registered === false) {
    return false;
  }
  keyValueStore.remove(reuseKey);
  keyValueStore.setItem(subscriptionOwnerKey, options.user_id);
  return true;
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
  return user && isPushNotificationsSupported() && hasPushChoice(user);
}

export function hasPushChoice(user) {
  return keyValueStore.getItem(userSubscriptionKey(user)) === "subscribed";
}

function parseServerKey(applicationServerKey) {
  return new Uint8Array(applicationServerKey.split("|"));
}

// Browsers refuse to subscribe with a new key until the old subscription is gone.
function hasOtherServerKey(subscription, applicationServerKey) {
  const currentKey = subscription.options?.applicationServerKey;
  return (
    !!currentKey &&
    new Uint8Array(currentKey).join() !==
      parseServerKey(applicationServerKey).join()
  );
}

async function createSubscription(
  pushManager,
  applicationServerKey,
  { sendConfirmation, userId, isWanted = () => true }
) {
  const subscription = await pushManager.subscribe({
    userVisibleOnly: true,
    applicationServerKey: parseServerKey(applicationServerKey),
  });

  let registered = false;
  try {
    registered =
      isWanted() &&
      (await sendSubscriptionToServer(subscription, {
        send_confirmation: sendConfirmation,
        user_id: userId,
      })) &&
      isWanted();
  } finally {
    if (!registered) {
      await subscription.unsubscribe();
    }
  }
  return registered;
}

export function allowSubscriptionReuse() {
  keyValueStore.setItem(reuseKey, "true");
}

// Resolves to false when the user has no working push subscription.
export async function register(user, applicationServerKey) {
  if (
    !isPushNotificationsSupported() ||
    Notification.permission !== "granted" ||
    !user
  ) {
    return false;
  }

  const { pushManager } = await navigator.serviceWorker.ready;
  const restore = () => restorePush(user, pushManager, applicationServerKey);

  // Tabs opening together would otherwise replace each other's subscription.
  try {
    return await navigator.locks.request(
      "discourse-push-subscription",
      { signal: AbortSignal.timeout(LOCK_TIMEOUT) },
      restore
    );
  } catch {
    // locks can be missing, or held by a stuck tab
    return restore();
  }
}

async function restorePush(user, pushManager, applicationServerKey) {
  let subscription;

  try {
    subscription = await pushManager.getSubscription();

    // Logging out only removes the subscription from the server. The next login
    // sends it back, as Safari may need a tap to replace it. A session can also end
    // while the server still delivers to it, so another user must not take it over.
    const canReuse =
      !!keyValueStore.getItem(reuseKey) &&
      keyValueStore.getItem(subscriptionOwnerKey) === String(user.id);

    if (
      subscription &&
      !hasOtherServerKey(subscription, applicationServerKey) &&
      (await sendSubscriptionToServer(subscription, {
        ...(!canReuse && { known_endpoint: subscription.endpoint }),
        user_id: user.id,
      }))
    ) {
      return true;
    }
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
    // the existing subscription may still deliver
    return true;
  }

  try {
    const isWanted = () => hasPushChoice(user);
    if (!isWanted()) {
      return false;
    }

    // The browser dropped the subscription, or it's one the server no longer uses.
    await subscription?.unsubscribe();
    return await createSubscription(pushManager, applicationServerKey, {
      sendConfirmation: false,
      userId: user.id,
      isWanted,
    });
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
    return false;
  }
}

export async function subscribe(callback, applicationServerKey, user) {
  if (!isPushNotificationsSupported()) {
    return;
  }

  try {
    const { pushManager } = await navigator.serviceWorker.ready;
    // Before permission is granted there is nothing to replace, and the prompt
    // has to open right after the user's tap.
    if (Notification.permission === "granted") {
      const existing = await pushManager.getSubscription();
      await existing?.unsubscribe();
    }
    const registered = await createSubscription(
      pushManager,
      applicationServerKey,
      { sendConfirmation: true, userId: user.id }
    );
    if (registered) {
      callback?.();
    }
    return registered;
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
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

export async function unsubscribe(user, callback, { optOut = false } = {}) {
  if (optOut) {
    // The browser may have lost the subscription this login registered.
    await ajax("/push_notifications/unsubscribe", {
      ...requestOptions,
      data: { current_session: true },
    });
  } else if (!isPushNotificationsSupported()) {
    return;
  }

  keyValueStore.setItem(userSubscriptionKey(user), "");
  callback?.();

  if (!isPushNotificationsSupported()) {
    return true;
  }

  try {
    const { pushManager } = await navigator.serviceWorker.ready;
    const subscription = await pushManager.getSubscription();
    if (subscription && (await subscription.unsubscribe()) && !optOut) {
      await ajax("/push_notifications/unsubscribe", {
        ...requestOptions,
        data: { subscription: subscription.toJSON() },
      });
    }
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
  }
  return true;
}
