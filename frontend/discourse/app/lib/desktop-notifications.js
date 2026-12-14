import { Promise } from "rsvp";
import { getAbsoluteURL, withoutPrefix } from "discourse/lib/get-url";
import KeyValueStore from "discourse/lib/key-value-store";
import discourseLater from "discourse/lib/later";
import { isPushRestorePending } from "discourse/lib/push-notifications";
import DiscourseURL from "discourse/lib/url";
import { formatUsername } from "discourse/lib/utilities";
import Site from "discourse/models/site";
import User from "discourse/models/user";
import { i18n } from "discourse-i18n";

let desktopNotifications;
let primaryTab = false;
let liveEnabled = false;
let havePermission = null;
let mbClientId = "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx";

const focusTrackerKey = "focus-tracker";
const context = "discourse_desktop_notifications_";
const keyValueStore = new KeyValueStore(context);

let desktopNotificationHandlers = [];
export function registerDesktopNotificationHandler(handler) {
  desktopNotificationHandlers.push(handler);
}
export function clearDesktopNotificationHandlers() {
  desktopNotificationHandlers = [];
}

// Called from an initializer
function init(messageBus, service) {
  desktopNotifications = service;
  liveEnabled = false;
  mbClientId = messageBus.clientId;

  if (!User.current()) {
    return;
  }

  try {
    keyValueStore.getItem(focusTrackerKey);
  } catch {
    // eslint-disable-next-line no-console
    console.info(
      "Discourse desktop notifications are disabled - localStorage denied."
    );
    return;
  }

  if (!("Notification" in window)) {
    // eslint-disable-next-line no-console
    console.info(
      "Discourse desktop notifications are disabled - not supported by browser"
    );
    return;
  }

  try {
    if (Notification.permission === "granted") {
      havePermission = true;
    } else if (Notification.permission === "denied") {
      havePermission = false;
      return;
    }
  } catch (e) {
    // eslint-disable-next-line no-console
    console.warn(
      "Notification is defined on window but is not responding correctly " + e
    );
  }

  liveEnabled = true;
  try {
    // Preliminary checks passed, continue with setup
    setupNotifications();
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error(e);
  }
}

function confirmNotification(siteSettings) {
  const notification = new Notification(
    i18n("notifications.popup.confirm_title", {
      site_title: siteSettings.title,
    }),
    {
      body: i18n("notifications.popup.confirm_body"),
      icon: siteSettings.site_logo_small_url || siteSettings.site_logo_url,
      tag: "confirm-subscription",
    }
  );

  const clickEventHandler = () => notification.close();

  notification.addEventListener("click", clickEventHandler);
  discourseLater(() => {
    notification.close();
    notification.removeEventListener("click", clickEventHandler);
  }, 10 * 1000);
}

// This function is only called if permission was granted
function setupNotifications() {
  window.addEventListener("storage", function (e) {
    // note: This event only fires when other tabs setItem()
    const key = e.key;
    if (key !== `${context}${focusTrackerKey}`) {
      return true;
    }
    primaryTab = false;
  });

  window.addEventListener("focus", function () {
    if (!primaryTab) {
      primaryTab = true;
      keyValueStore.setItem(focusTrackerKey, mbClientId);
    }
  });

  if (
    document &&
    typeof document.hidden !== "undefined" &&
    document["hidden"]
  ) {
    primaryTab = false;
  } else {
    primaryTab = true;
    keyValueStore.setItem(focusTrackerKey, mbClientId);
  }
}

function canUserReceiveNotifications(user) {
  if (!primaryTab) {
    return false;
  }

  if (user.isInDoNotDisturb()) {
    return false;
  }

  return desktopNotifications.shouldShowBrowserAlerts(user);
}

// Call-in point from message bus
async function onNotification(data, siteSettings, user, appEvents) {
  // handlers run first: the permission request below can reject, or stay
  // pending until a background tab is shown again
  desktopNotificationHandlers.forEach((handler) =>
    handler(data, siteSettings, user)
  );

  const showNotifications = canUserReceiveNotifications(user) && liveEnabled;

  if (showNotifications) {
    await requestPermission();
    const { title, options } = notificationDetails(data, siteSettings);
    return showDesktopNotification(
      title,
      options,
      data.post_url,
      appEvents,
      user
    );
  }
}

export function notificationDetails(data, siteSettings) {
  const notificationTitle =
    data.translated_title ||
    i18n(i18nKey(data.notification_type), {
      site_title: siteSettings.title,
      topic: data.topic_title,
      username: formatUsername(data.username),
      group_name: data.group_name,
    });

  const notificationIcon =
    siteSettings.site_logo_small_url || siteSettings.site_logo_url;
  const notificationTag =
    "discourse-notification-" + siteSettings.title + "-" + (data.topic_id || 0);

  return {
    title: notificationTitle,
    options: {
      body: data.excerpt,
      icon: notificationIcon,
      tag: notificationTag,
    },
  };
}

export function showWorkerNotification(registration, title, options, url) {
  return registration.showNotification(title, {
    ...options,
    data: { url: withoutPrefix(url || "/"), baseUrl: getAbsoluteURL("") },
  });
}

export async function showDesktopNotification(
  title,
  options,
  url,
  appEvents,
  user
) {
  let notification;
  try {
    notification = new Notification(title, options);
  } catch (error) {
    // Some mobile browsers only support persistent notifications.
    if (!(error instanceof TypeError) || !navigator.serviceWorker?.controller) {
      throw error;
    }

    const registration = await navigator.serviceWorker.ready;
    if (
      !isPushRestorePending(user) ||
      user !== User.current() ||
      user.isInDoNotDisturb()
    ) {
      return;
    }
    return showWorkerNotification(registration, title, options, url);
  }

  notification.addEventListener(
    "click",
    () => {
      DiscourseURL.routeTo(url);
      appEvents.trigger("desktop-notification-opened", { url });
      notification.close();
    },
    { once: true }
  );
}

// Utility function
// Wraps Notification.requestPermission in a Promise
function requestPermission() {
  if (havePermission === true) {
    return Promise.resolve();
  } else if (havePermission === false) {
    return Promise.reject();
  } else {
    return new Promise(function (resolve, reject) {
      Notification.requestPermission(function (status) {
        if (status === "granted") {
          resolve();
        } else {
          reject();
        }
      });
    });
  }
}

function i18nKey(notification_type) {
  return (
    "notifications.popup." +
    Site.current().get("notificationLookup")[notification_type]
  );
}

function alertChannel(user) {
  return `/notification-alert/${user.get("id")}`;
}

function unsubscribe(bus, user) {
  bus.unsubscribe(alertChannel(user));
}

function disable() {
  keyValueStore.setItem("notifications-disabled", "disabled");
}

export {
  context,
  init,
  onNotification,
  unsubscribe,
  alertChannel,
  confirmNotification,
  disable,
  canUserReceiveNotifications,
};
