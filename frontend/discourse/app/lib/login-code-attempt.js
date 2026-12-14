import { tracked } from "@glimmer/tracking";
import cookie, { removeCookie } from "discourse/lib/cookie";
import DiscourseURL from "discourse/lib/url";

export function redirectAfterLogin(redirectUrl) {
  const destinationUrl = cookie("destination_url");
  if (redirectUrl) {
    DiscourseURL.redirectTo(redirectUrl);
  } else if (destinationUrl) {
    removeCookie("destination_url");
    DiscourseURL.redirectTo(destinationUrl);
  } else {
    DiscourseURL.redirectTo("/");
  }
}

// The login route outlives each form when browser history changes the login mode.
export default class LoginCodeAttempt {
  @tracked verifying = false;
  pending;

  codeSent(email, resendAvailableAt) {
    this.pending = { email, resendAvailableAt };
  }

  clear() {
    this.pending = null;
  }

  async verify(request) {
    this.verifying = true;
    try {
      const result = await request();
      // New accounts still need the form to finish any pending avatar upload.
      if (
        !result?.account_created &&
        (result?.user || result?.success === "OK")
      ) {
        this.clear();
        redirectAfterLogin(result.redirect_url);
        return;
      }
      return result;
    } finally {
      this.verifying = false;
    }
  }
}
