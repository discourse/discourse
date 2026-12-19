import { isEmpty } from "@ember/utils";
import { isTesting } from "discourse/lib/environment";
import getURL from "discourse/lib/get-url";
import { helperContext } from "discourse/lib/helpers";
import {
  allowSubscriptionReuse,
  keyValueStore as pushNotificationKeyValueStore,
  userSubscriptionKey,
} from "discourse/lib/push-notifications";

export default function logout({ redirect } = {}) {
  const { currentUser, keyValueStore, siteSettings } = helperContext();

  // Keep this browser's push opt-in so it resumes when the same user logs back in
  const pushOptInKey =
    currentUser &&
    pushNotificationKeyValueStore.context + userSubscriptionKey(currentUser);

  keyValueStore.removeKeys((key) => key !== pushOptInKey);
  allowSubscriptionReuse();

  if (isTesting()) {
    return;
  }

  window.location = isEmpty(redirect)
    ? getURL(siteSettings.login_required ? "/login" : "/")
    : redirect;
}
