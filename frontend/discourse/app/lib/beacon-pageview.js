import EmbedMode from "discourse/lib/embed-mode";
import getURL from "discourse/lib/get-url";

let _pendingBeaconRequests = 0;

export function hasPendingBeaconRequests() {
  return _pendingBeaconRequests > 0;
}

export async function sendBeaconPageview({
  sessionId,
  url,
  referrer,
  topicId,
  adminPage,
  navigation,
}) {
  if (!sessionId) {
    return;
  }

  const body = {
    session_id: sessionId,
    url,
    referrer,
    language: navigator.language,
  };
  if (topicId) {
    body.topic_id = topicId;
  }
  if (navigation) {
    body.navigation = true;
  }
  if (EmbedMode.enabled) {
    body.embed = true;
  }

  _pendingBeaconRequests++;
  try {
    if (adminPage) {
      const page = await adminPage;
      if (page) {
        body.admin_page = page.i18nKey;
        body.admin_page_dynamic_title = page.dynamicTitle;
      }
    }
    await fetch(getURL("/srv/pv"), {
      method: "POST",
      keepalive: true,
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
  } finally {
    _pendingBeaconRequests--;
  }
}
