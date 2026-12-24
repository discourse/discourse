import { isEmpty } from "@ember/utils";
import { isDevelopment } from "discourse/lib/environment";

export function eventHasLivestream(event) {
  if (!event?.livestream) {
    return false;
  }

  // A successful RSVP can unlock the webinar before the URL is fetched again.
  if (event.zoomRegistrationRequired != null) {
    return !event.zoomRegistrationRequired;
  }

  return !isEmpty(event.livestreamUrl);
}

export function usesExternalZoom(event) {
  // Only form-protected Zoom events carry a registration flag. False means registered.
  return (
    event?.isZoomLivestream === false &&
    event.zoomRegistrationRequired === false
  );
}

export function shouldIgnoreZoomTimeframe(currentUser, event) {
  return (
    isDevelopment() &&
    Boolean(
      (currentUser?.staff ||
        (!currentUser && event?.allowAnonymousLivestream)) &&
      new URLSearchParams(window.location.search).get("showzoom")
    )
  );
}

export function zoomRouteOptions(currentUser, event) {
  return {
    queryParams: {
      showzoom: shouldIgnoreZoomTimeframe(currentUser, event) ? "1" : null,
    },
  };
}
