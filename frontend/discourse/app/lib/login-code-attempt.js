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
  @tracked pendingApproval = false;
  @tracked sending;
  @tracked verifying = false;
  pending;

  get email() {
    return this.sending?.email ?? this.pending?.email;
  }

  send(email, request) {
    this.sending ??= { email, promise: this.#send(request) };
    return this.sending.promise;
  }

  clear() {
    this.pending = null;
    this.pendingApproval = false;
  }

  async verify(request, saveAvatar) {
    this.verifying = true;
    try {
      const result = await request();
      if (result?.pending_approval) {
        this.pending = null;
        this.pendingApproval = true;
        return result;
      }

      if (
        !result?.account_created &&
        !result?.user &&
        result?.success !== "OK"
      ) {
        return result;
      }

      try {
        if (result.account_created) {
          await saveAvatar?.(result);
        }
      } finally {
        this.clear();
        redirectAfterLogin(result.redirect_url);
      }
    } finally {
      this.verifying = false;
    }
  }

  async #send(request) {
    try {
      const result = await request();
      if (result && !result.error) {
        this.pending = result;
      }
      return result;
    } finally {
      this.sending = null;
    }
  }
}
