import { ajax } from "discourse/lib/ajax";
import { helperContext } from "discourse/lib/helpers";
import KeyValueStore from "discourse/lib/key-value-store";

export const keyValueStore = new KeyValueStore("discourse_push_notifications_");
export const consentPromptDismissedKey = "dismissed-prompt";

export function userSubscriptionKey(user) {
  return `subscribed-${user.get("id")}`;
}

// Set once the server has accepted a subscription during this login.
const registeredKey = "registered";

const LOCK_TIMEOUT = 60000;
// Settle when the request never reaches the server, instead of hanging.
const requestOptions = { type: "POST", ignoreUnsent: false, timeout: 30000 };

async function sendSubscriptionToServer(subscription, options) {
  const { registered } = await ajax("/push_notifications/subscribe", {
    ...requestOptions,
    data: { subscription: subscription.toJSON(), ...options },
  });
  return registered !== false;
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

function parseServerKey(applicationServerKey) {
  return new Uint8Array(applicationServerKey.split("|"));
}

// Push services reject messages signed with another key, and browsers refuse to
// subscribe with a new key until the old subscription is gone.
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
      !isRevoked(subscription) &&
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
  if (registered) {
    keyValueStore.setItem(registeredKey, "true");
  }
  return registered;
}

export function forgetRegistration() {
  keyValueStore.remove(registeredKey);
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
  if (!navigator.locks) {
    return restore();
  }

  try {
    return await navigator.locks.request(
      "discourse-push-subscription",
      { signal: AbortSignal.timeout(LOCK_TIMEOUT) },
      restore
    );
  } catch {
    // a stuck tab must not keep the others from restoring push
    return restore();
  }
}

async function restorePush(user, pushManager, applicationServerKey) {
  let subscription;

  try {
    subscription = await pushManager.getSubscription();

    // Logging out removes the subscription from the server but not from the browser.
    // The first check after logging in sends it back, as Safari may need a tap to
    // replace it. After that, one the server doesn't know has expired.
    const wasRegistered = !!keyValueStore.getItem(registeredKey);

    if (
      subscription &&
      !isRevoked(subscription) &&
      !hasOtherServerKey(subscription, applicationServerKey) &&
      (await sendSubscriptionToServer(subscription, {
        ...(wasRegistered && { known_endpoint: subscription.endpoint }),
        user_id: user.id,
      }))
    ) {
      keyValueStore.setItem(registeredKey, "true");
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

export async function subscribe(callback, applicationServerKey) {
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
      { sendConfirmation: true }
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
