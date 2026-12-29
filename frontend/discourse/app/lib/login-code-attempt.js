import { tracked } from "@glimmer/tracking";
import { isDestroying } from "@ember/destroyable";
import { ajax } from "discourse/lib/ajax";
import { extractError, isReadOnlyError } from "discourse/lib/ajax-error";
import cookie, { removeCookie } from "discourse/lib/cookie";
import { applyBehaviorTransformer } from "discourse/lib/transformer";
import DiscourseURL from "discourse/lib/url";

const RESEND_COOLDOWN_MS = 30_000;

function redirectAfterLogin(redirectUrl) {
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

// Only steps that can resume without retaining the user's code or credentials
// belong to the attempt. The login controller keeps it across mode changes.
export default class LoginCodeAttempt {
  @tracked email;
  @tracked error;
  @tracked resendAvailableAt;
  @tracked sending = false;
  @tracked step;
  #verifying = tracked(false);

  constructor(initialStep = "email") {
    this.step = initialStep;
    if (initialStep === "code") {
      this.resendAvailableAt = Date.now() + RESEND_COOLDOWN_MS;
    }
  }

  get busy() {
    return this.sending || this.verifying;
  }

  get verifying() {
    return this.#verifying.value;
  }

  fresh() {
    // Leaving login clears the form, but a pending verification can still sign the user in.
    const attempt = new LoginCodeAttempt();
    attempt.#verifying = this.#verifying;
    return attempt;
  }

  canResume(email) {
    return (
      this.step !== "pending-approval" &&
      (!email ||
        !this.email ||
        this.email.toLowerCase() === email.toLowerCase())
    );
  }

  changeEmail() {
    this.email = null;
    this.step = "email";
    this.error = null;
    this.resendAvailableAt = null;
  }

  async send(email, options) {
    if (this.busy) {
      return false;
    }

    this.sending = true;
    this.email = email;
    this.error = null;
    try {
      const result = await this.#requestCode(email, options);
      if (result?.error || result?.success === false) {
        this.error = result.error || result.message;
        return false;
      }

      this.step = "code";
      this.resendAvailableAt = Date.now() + RESEND_COOLDOWN_MS;
      return true;
    } finally {
      this.sending = false;
    }
  }

  async verify(
    data,
    { context, createAccount, readOnlyLoginMessage, saveAvatar }
  ) {
    if (this.busy) {
      return;
    }

    this.#verifying.value = true;
    this.error = null;
    let loggedIn = false;
    try {
      const endpoint =
        context === "password-reset"
          ? "/session/password-reset-code/verify"
          : "/session/login-code/verify";
      const request = () => ajax(endpoint, { type: "POST", data });
      const result = createAccount
        ? await applyBehaviorTransformer(
            "create-account",
            request,
            data.signup_token ? { codeLogin: true, data } : { codeLogin: true }
          )
        : await request();

      if (result?.error || result?.success === false) {
        this.error = result.error || result.message;
        return result;
      }

      if (result?.pending_approval) {
        this.step = "pending-approval";
        return result;
      }

      if (result?.account_created || result?.user || result?.success === "OK") {
        loggedIn = true;
        await this.#finishLogin(result, saveAvatar);
        return;
      }

      return result;
    } catch (error) {
      this.error = isReadOnlyError(error)
        ? readOnlyLoginMessage
        : extractError(error);
    } finally {
      if (!loggedIn) {
        this.#verifying.value = false;
      }
    }
  }

  async #finishLogin(result, saveAvatar) {
    try {
      if (result.account_created && !isDestroying(this)) {
        await saveAvatar?.(result);
      }
    } finally {
      if (!isDestroying(this)) {
        redirectAfterLogin(result.redirect_url);
      }
    }
  }

  #requestCode(email, { context, inviteKey, signupContext }) {
    if (context === "password-reset") {
      return ajax("/session/forgot_password", {
        type: "POST",
        data: { login: email.trim() },
      });
    }

    return applyBehaviorTransformer(
      "request-login-code",
      async () => {
        const honeypot = await ajax("/session/hp.json");
        return ajax("/session/login-code", {
          type: "POST",
          data: {
            email,
            signup: context === "signup",
            invite_key: context === "invite" ? inviteKey : undefined,
            signup_context: context === "signup" ? signupContext : undefined,
            password_confirmation: honeypot.value,
            challenge: honeypot.challenge.split("").reverse().join(""),
          },
        });
      },
      { context, isInvite: context === "invite", resend: this.step === "code" }
    );
  }
}
