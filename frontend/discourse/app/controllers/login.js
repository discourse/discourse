import { tracked } from "@glimmer/tracking";
import Controller, { inject as controller } from "@ember/controller";
import { action, computed } from "@ember/object";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import { isEmpty } from "@ember/utils";
import ForgotPassword from "discourse/components/modal/forgot-password";
import NotActivatedModal from "discourse/components/modal/not-activated";
import { ajax } from "discourse/lib/ajax";
import { isReadOnlyError, popupAjaxError } from "discourse/lib/ajax-error";
import cookie, { removeCookie } from "discourse/lib/cookie";
import escape from "discourse/lib/escape";
import getURL from "discourse/lib/get-url";
import LoginCodeAttempt from "discourse/lib/login-code-attempt";
import { sanitize } from "discourse/lib/text";
import { areCookiesEnabled } from "discourse/lib/utilities";
import {
  getPasskeyCredential,
  isWebauthnSupported,
} from "discourse/lib/webauthn";
import { findAll } from "discourse/models/login-method";
import { SECOND_FACTOR_METHODS } from "discourse/models/user";
import { i18n } from "discourse-i18n";

export default class LoginPageController extends Controller {
  @service siteSettings;

  @service capabilities;
  @service dialog;
  // eslint-disable-next-line discourse/no-unused-services
  @service site; // used in the route template
  @service login;
  @service modal;
  @controller application;

  @tracked loggedIn = false;
  @tracked codeLoginAttempt = new LoginCodeAttempt();
  @tracked showLoginButtons = true;
  @tracked showLogin = true;
  @tracked showSecondFactor = false;
  @tracked loginPassword = "";
  @tracked loginName = "";
  @tracked secondFactorMethod = SECOND_FACTOR_METHODS.TOTP;
  @tracked securityKeyCredential;
  @tracked otherMethodAllowed;
  @tracked secondFactorRequired;
  @tracked backupEnabled;
  @tracked totpEnabled;
  @tracked showSecurityKey;
  @tracked securityKeyChallenge;
  @tracked securityKeyAllowedCredentialIds;
  @tracked secondFactorToken;
  @tracked flash;
  @tracked flashAnnouncementKey = 0;
  @tracked flashType;

  /** @type {string | null} */
  @tracked loginMode = null;
  queryParams = [{ loginMode: "mode" }];
  #loggingIn = tracked(false);

  @computed("siteSettings.enable_local_logins")
  get canLoginLocal() {
    return this.siteSettings.enable_local_logins;
  }

  get canUseCodeLogin() {
    return (
      this.siteSettings.enable_local_logins_via_code &&
      this.siteSettings.enable_local_logins_via_email &&
      this.siteSettings.enable_local_logins
    );
  }

  get loginEmail() {
    const email = this.loginName?.trim();
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? email : "";
  }

  get showCodeLoginForm() {
    return this.canUseCodeLogin && this.loginMode === "code";
  }

  @computed("siteSettings.enable_local_logins_via_email")
  get canLoginLocalWithEmail() {
    return this.siteSettings.enable_local_logins_via_email;
  }

  get isAwaitingApproval() {
    return (
      this.awaitingApproval &&
      !this.canLoginLocal &&
      !this.canLoginLocalWithEmail
    );
  }

  get loggingIn() {
    return this.#loggingIn.value || this.codeLoginAttempt.verifying;
  }

  get loginDisabled() {
    return this.loggingIn || this.loggedIn;
  }

  get bodyClasses() {
    const classes = ["login-body"];
    if (this.isAwaitingApproval) {
      classes.push("awaiting-approval");
    }
    if (
      this.hasAtLeastOneLoginButton &&
      !this.showSecondFactor &&
      !this.showSecurityKey
    ) {
      classes.push("has-alt-auth");
    }
    if (!this.canLoginLocal) {
      classes.push("no-local-login");
    }
    if (this.showSecondFactor || this.showSecurityKey) {
      classes.push("second-factor");
    }
    if (this.showCodeLoginForm) {
      classes.push("code-login");
    }
    return classes.join(" ");
  }

  get canUsePasskeys() {
    return (
      this.siteSettings.enable_local_logins &&
      this.siteSettings.enable_passkeys &&
      isWebauthnSupported()
    );
  }

  get hasAtLeastOneLoginButton() {
    return findAll().length > 0 || this.canUsePasskeys;
  }

  get hasNoLoginOptions() {
    return !this.hasAtLeastOneLoginButton && !this.canLoginLocal;
  }

  get loginButtonLabel() {
    return this.loggingIn ? "login.logging_in" : "login.title";
  }

  get loginHeaderTitle() {
    return i18n(
      this.showCodeLoginForm ? "code_login.login_title" : "login.header_title"
    );
  }

  get showSignupLink() {
    return this.application.canSignUp && !this.showSecondFactor;
  }

  @action
  async passkeyLogin(mediation = "optional") {
    if (this.loginDisabled) {
      return;
    }

    try {
      const publicKeyCredential = await getPasskeyCredential(
        (e) => this.dialog.alert(e),
        mediation,
        this.capabilities.isFirefox
      );

      if (publicKeyCredential && !this.loginDisabled) {
        this.#loggingIn.value = true;
        let authResult;
        try {
          authResult = await ajax("/session/passkey/auth.json", {
            type: "POST",
            data: { publicKeyCredential },
          });
        } catch (e) {
          this.#loggingIn.value = false;
          popupAjaxError(e);
          return;
        }

        if (authResult && !authResult.error) {
          const destinationUrl = cookie("destination_url");
          if (destinationUrl) {
            removeCookie("destination_url");
            window.location.assign(destinationUrl);
          } else {
            window.location.reload();
          }
        } else {
          this.#loggingIn.value = false;
          this.dialog.alert({
            message: trustHTML(sanitize(authResult.error)),
          });
        }
      }
    } catch (e) {
      popupAjaxError(e);
    }
  }

  @action
  handleForgotPassword(event) {
    event.preventDefault();
    this.flash = null;

    this.modal.show(ForgotPassword, {
      model: {
        emailOrUsername: this.siteSettings.hide_email_address_taken
          ? this.loginEmail || null
          : this.loginName,
      },
    });
  }

  resetLoginMode() {
    this.codeLoginAttempt = this.codeLoginAttempt.fresh();
    this.loginMode = null;
  }

  @action
  showCodeLogin() {
    if (this.loginDisabled) {
      return;
    }

    this.flash = null;
    if (!this.codeLoginAttempt.canResume(this.loginEmail)) {
      this.codeLoginAttempt = this.codeLoginAttempt.fresh();
    }
    this.loginMode = "code";
  }

  @action
  usePassword(email) {
    if (
      !this.secondFactorRequired &&
      typeof email === "string" &&
      email !== this.loginEmail
    ) {
      this.loginName = email;
    }
    this.loginMode = null;
  }

  @action
  securityKeyCredentialChanged(value) {
    this.securityKeyCredential = value;
  }

  @action
  flashChanged(value) {
    this.flash = value;
    if (value) {
      this.flashAnnouncementKey++;
    }
  }

  @action
  flashTypeChanged(value) {
    this.flashType = value;
  }

  @action
  loginNameChanged(event) {
    this.loginName = event.target.value;
  }

  @action
  loginPasswordChanged(event) {
    this.loginPassword = event.target.value;
  }

  @action
  secondFactorTokenChanged(token) {
    this.secondFactorToken = token;
  }

  @action
  showNotActivated(props) {
    this.modal.show(NotActivatedModal, { model: props });
  }

  @action
  async localLogin() {
    if (this.loginDisabled) {
      return;
    }
    const { loginName, loginPassword } = this;
    if (isEmpty(loginName) || isEmpty(loginPassword)) {
      this.#setFlash(i18n("login.blank_username_or_password"), "error");
      return;
    }

    try {
      this.#loggingIn.value = true;
      this.flash = null;
      const result = await ajax("/session", {
        type: "POST",
        data: {
          login: loginName,
          password: loginPassword,
          second_factor_token:
            this.securityKeyCredential || this.secondFactorToken,
          second_factor_method: this.secondFactorMethod,
          timezone: moment.tz.guess(),
        },
      });
      if (result?.error) {
        this.#loggingIn.value = false;
        this.flash = null;
        this.flashType = "error";

        if (
          (result.security_key_enabled || result.totp_enabled) &&
          !this.secondFactorRequired
        ) {
          // The fields may have changed while the password request was pending.
          this.loginName = loginName;
          this.loginPassword = loginPassword;
          this.otherMethodAllowed = result.multiple_second_factor_methods;
          this.secondFactorRequired = true;
          this.showLoginButtons = false;
          this.backupEnabled = result.backup_enabled;
          this.totpEnabled = result.totp_enabled;
          this.showSecondFactor = result.totp_enabled;
          this.showSecurityKey = result.security_key_enabled;
          this.secondFactorMethod = result.security_key_enabled
            ? SECOND_FACTOR_METHODS.SECURITY_KEY
            : SECOND_FACTOR_METHODS.TOTP;
          this.securityKeyChallenge = result.challenge;
          this.securityKeyAllowedCredentialIds = result.allowed_credential_ids;

          return;
        } else if (result.reason === "not_activated") {
          this.showNotActivated({
            username: loginName,
            sentTo: escape(result.sent_to_email),
            currentEmail: escape(result.current_email),
          });
        } else if (result.reason === "suspended") {
          this.dialog.alert({ message: trustHTML(sanitize(result.error)) });
        } else if (result.reason === "expired") {
          this.#setFlash(
            trustHTML(
              i18n("login.password_expired", {
                reset_url: getURL("/password-reset"),
              })
            ),
            "error"
          );
        } else {
          this.#setFlash(result.error, "error");
        }
      } else {
        this.loggedIn = true;
        // Trigger the browser's password manager using the hidden static login form:
        const _form = document.getElementById("hidden-login-form");
        if (_form) {
          const set = (key, value) => {
            _form.querySelector(`input[name=${key}]`).value = value;
          };

          set("username", loginName);
          set("password", loginPassword);

          const destinationUrl = cookie("destination_url");

          if (destinationUrl) {
            removeCookie("destination_url");
            set("redirect", destinationUrl);
          } else {
            set("redirect", window.location.href);
          }

          _form.submit();
        }
      }
    } catch (e) {
      // Failed to login
      this.#loggingIn.value = false;
      if (e.jqXHR?.status === 429) {
        this.#setFlash(i18n("login.rate_limit"), "error");
      } else if (isReadOnlyError(e)) {
        this.#setFlash(this.login.readOnlyLoginMessage, "error");
      } else if (!areCookiesEnabled()) {
        this.#setFlash(i18n("login.cookies_error"), "error");
      } else {
        this.#setFlash(i18n("login.error"), "error");
      }
    }
  }

  @action
  externalLogin(loginMethod) {
    if (!this.loginDisabled) {
      this.login.externalLogin(loginMethod, {
        setLoggingIn: (value) => (this.#loggingIn.value = value),
      });
    }
  }

  @action
  createAccount() {
    // This makes the UX a little bit nicer by auto-filling the email/username when switching from /login to /signup
    if (this.loginName?.indexOf("@") > 0) {
      this.send("showCreateAccount", { accountEmail: this.loginName });
    } else {
      this.send("showCreateAccount", { accountUsername: this.loginName });
    }
  }

  #setFlash(message, type) {
    this.flash = message;
    this.flashType = type;
    if (message) {
      this.flashAnnouncementKey++;
    }
  }
}
