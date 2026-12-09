import Controller from "@ember/controller";
import { action, computed } from "@ember/object";
import { service } from "@ember/service";
import { ajax } from "discourse/lib/ajax";
import { extractError } from "discourse/lib/ajax-error";
import { withoutPrefix } from "discourse/lib/get-url";
import DiscourseURL from "discourse/lib/url";
import { getWebauthnCredential } from "discourse/lib/webauthn";
import { SECOND_FACTOR_METHODS } from "discourse/models/user";
import { i18n } from "discourse-i18n";

const { TOTP, BACKUP_CODE, SECURITY_KEY, PASSKEY } = SECOND_FACTOR_METHODS;

export default class SecondFactorAuthController extends Controller {
  @service router;

  TOTP = TOTP;
  BACKUP_CODE = BACKUP_CODE;
  SECURITY_KEY = SECURITY_KEY;
  PASSKEY = PASSKEY;
  queryParams = ["nonce"];

  /** @type {string | null} */
  message = null;
  loadError = false;
  messageIsError = false;

  /** @type {string | null} */
  secondFactorToken = null;

  /** @type {number | null} */
  userSelectedMethod = null;
  isLoading = false;

  @computed("model.totp_enabled")
  get totpEnabled() {
    return this.model?.totp_enabled;
  }

  @computed("model.backup_enabled")
  get backupCodesEnabled() {
    return this.model?.backup_enabled;
  }

  @computed("model.security_keys_enabled")
  get securityKeysEnabled() {
    return this.model?.security_keys_enabled;
  }

  @computed("model.passkeys_enabled")
  get passkeysEnabled() {
    return this.model?.passkeys_enabled;
  }

  @computed("model.allowed_methods")
  get allowedMethods() {
    return this.model?.allowed_methods ?? [];
  }

  @computed("model.description")
  get customDescription() {
    return this.model?.description;
  }

  @computed("shownSecondFactorMethod")
  get showTotpForm() {
    return this.shownSecondFactorMethod === TOTP;
  }

  @computed("shownSecondFactorMethod")
  get showSecurityKeyForm() {
    return this.shownSecondFactorMethod === SECURITY_KEY;
  }

  @computed("shownSecondFactorMethod")
  get showPasskeyForm() {
    return this.shownSecondFactorMethod === PASSKEY;
  }

  @computed("shownSecondFactorMethod")
  get showBackupCodesForm() {
    return this.shownSecondFactorMethod === BACKUP_CODE;
  }

  @computed("allowedMethods.[]", "totpEnabled")
  get totpAvailable() {
    return this.totpEnabled && this.allowedMethods.includes(TOTP);
  }

  @computed("allowedMethods.[]", "backupCodesEnabled")
  get backupCodesAvailable() {
    return this.backupCodesEnabled && this.allowedMethods.includes(BACKUP_CODE);
  }

  @computed("allowedMethods.[]", "securityKeysEnabled")
  get securityKeysAvailable() {
    return (
      this.securityKeysEnabled && this.allowedMethods.includes(SECURITY_KEY)
    );
  }

  @computed("allowedMethods.[]", "passkeysEnabled")
  get passkeysAvailable() {
    return this.passkeysEnabled && this.allowedMethods.includes(PASSKEY);
  }

  @computed(
    "userSelectedMethod",
    "passkeysAvailable",
    "securityKeysAvailable",
    "totpAvailable",
    "backupCodesAvailable"
  )
  get shownSecondFactorMethod() {
    if (this.userSelectedMethod !== null) {
      return this.userSelectedMethod;
    }
    if (this.passkeysAvailable) {
      return PASSKEY;
    }
    if (this.securityKeysAvailable) {
      return SECURITY_KEY;
    }
    if (this.totpAvailable) {
      return TOTP;
    }
    if (this.backupCodesAvailable) {
      return BACKUP_CODE;
    }
    return null;
  }

  @computed(
    "shownSecondFactorMethod",
    "passkeysAvailable",
    "securityKeysAvailable",
    "totpAvailable",
    "backupCodesAvailable"
  )
  get alternativeMethods() {
    const alts = [];
    if (this.passkeysAvailable && this.shownSecondFactorMethod !== PASSKEY) {
      alts.push({
        id: PASSKEY,
        translationKey: "login.second_factor_toggle.passkey",
        class: "passkey",
      });
    }

    if (
      this.securityKeysAvailable &&
      this.shownSecondFactorMethod !== SECURITY_KEY
    ) {
      alts.push({
        id: SECURITY_KEY,
        translationKey: "login.second_factor_toggle.security_key",
        class: "security-key",
      });
    }

    if (this.totpAvailable && this.shownSecondFactorMethod !== TOTP) {
      alts.push({
        id: TOTP,
        translationKey: "login.second_factor_toggle.totp",
        class: "totp",
      });
    }

    if (
      this.backupCodesAvailable &&
      this.shownSecondFactorMethod !== BACKUP_CODE
    ) {
      alts.push({
        id: BACKUP_CODE,
        translationKey: "login.second_factor_toggle.backup_code",
        class: "backup-code",
      });
    }

    return alts;
  }

  @computed("shownSecondFactorMethod")
  get secondFactorTitle() {
    switch (this.shownSecondFactorMethod) {
      case TOTP:
        return i18n("login.second_factor_title");
      case SECURITY_KEY:
        return i18n("login.second_factor_title");
      case PASSKEY:
        return i18n("login.second_factor_title");
      case BACKUP_CODE:
        return i18n("login.second_factor_backup_title");
    }
  }

  @computed("shownSecondFactorMethod")
  get secondFactorDescription() {
    switch (this.shownSecondFactorMethod) {
      case TOTP:
        return i18n("login.second_factor_description");
      case SECURITY_KEY:
        return i18n("login.security_key_description");
      case PASSKEY:
        return i18n("login.passkey_2fa_description");
      case BACKUP_CODE:
        return i18n("login.second_factor_backup_description");
    }
  }

  @computed("messageIsError")
  get alertClass() {
    if (this.messageIsError) {
      return "alert-error";
    } else {
      return "alert-success";
    }
  }

  @computed("showTotpForm", "showBackupCodesForm")
  get inputFormClass() {
    if (this.showTotpForm) {
      return "totp-token";
    } else if (this.showBackupCodesForm) {
      return "backup-code-token";
    }
  }

  @computed("secondFactorToken")
  get isSecondFactorTokenValid() {
    return this.secondFactorToken?.length > 0;
  }

  resetState() {
    this.set("message", null);
    this.set("messageIsError", false);
    this.set("secondFactorToken", null);
    this.set("userSelectedMethod", null);
    this.set("loadError", false);
    this.set("autoTriggeredPasskey", false);
  }

  maybeAutoTriggerPasskey() {
    if (this.passkeysAvailable && !this.autoTriggeredPasskey) {
      this.set("autoTriggeredPasskey", true);
      this.authenticatePasskey({ silent: true });
    }
  }

  displayError(message) {
    this.set("message", message);
    this.set("messageIsError", true);
  }

  displaySuccess(message) {
    this.set("message", message);
    this.set("messageIsError", false);
  }

  async verifySecondFactor(data) {
    this.set("isLoading", true);

    try {
      const response = await ajax("/session/2fa", {
        type: "POST",
        data: {
          ...data,
          second_factor_method: this.shownSecondFactorMethod,
          nonce: this.nonce,
        },
      });

      const callbackResponse = await ajax(response.callback_path, {
        type: response.callback_method,
        data: { second_factor_nonce: this.nonce },
      });

      this.displaySuccess(i18n("second_factor_auth.redirect_after_success"));

      const destination =
        callbackResponse.redirect_url || response.redirect_url;
      if (callbackResponse.generated_api_key) {
        // A generated key is only available in this response. Keep it out of the URL and browser storage.
        const transition = this.router.transitionTo(withoutPrefix(destination));
        transition.data.generatedApiKey = callbackResponse.generated_api_key;
        transition.data.generatedApiKeyDetails = callbackResponse.key;
        await transition;
      } else if (callbackResponse.reload) {
        DiscourseURL.redirectTo(destination);
      } else {
        DiscourseURL.routeTo(destination);
      }
    } catch (error) {
      this.displayError(extractError(error));
    } finally {
      this.set("isLoading", false);
    }
  }

  @action
  useAnotherMethod(newMethod, event) {
    event?.preventDefault();
    this.set("userSelectedMethod", newMethod);
  }

  @action
  authenticateSecurityKey() {
    getWebauthnCredential(
      this.model.challenge,
      this.model.allowed_credential_ids,
      (credentialData) => {
        this.verifySecondFactor({ second_factor_token: credentialData });
      },
      (errorMessage) => {
        this.displayError(errorMessage);
      },
      { userVerification: "discouraged" }
    );
  }

  @action
  authenticatePasskey(options = {}) {
    const silent = options?.silent === true;
    getWebauthnCredential(
      this.model.challenge,
      this.model.passkey_allowed_credential_ids,
      (credentialData) => {
        this.verifySecondFactor({ second_factor_token: credentialData });
      },
      (errorMessage) => {
        if (!silent) {
          this.displayError(errorMessage);
        }
      },
      { userVerification: "required" }
    );
  }

  @action
  authenticateToken() {
    this.verifySecondFactor({ second_factor_token: this.secondFactorToken });
  }
}
