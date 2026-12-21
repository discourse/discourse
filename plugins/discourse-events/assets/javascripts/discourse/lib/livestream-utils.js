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
  if (isEmpty(event?.livestreamUrl)) {
    return false;
  }

  if (event.isZoomLivestream === false) {
    // A non-Zoom livestream keeps its cached embed when there is one.
    return isEmpty(event.livestreamOnebox);
  }

  return !event.zoomRegistrationRequired;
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
