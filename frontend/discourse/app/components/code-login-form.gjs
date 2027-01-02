import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { associateDestroyableChild } from "@ember/destroyable";
import { action } from "@ember/object";
import didInsert from "@ember/render-modifiers/modifiers/did-insert";
import didUpdate from "@ember/render-modifiers/modifiers/did-update";
import { cancel, schedule } from "@ember/runloop";
import { service } from "@ember/service";
import { trustHTML } from "@ember/template";
import CodeLoginNameField from "discourse/components/code-login-form/name-field";
import CodeLoginUsernameField from "discourse/components/code-login-form/username-field";
import Form from "discourse/components/form";
import AvatarSelectorModal from "discourse/components/modal/avatar-selector";
import PluginOutlet from "discourse/components/plugin-outlet";
import SecondFactorForm from "discourse/components/second-factor-form";
import SecurityKeyForm from "discourse/components/security-key-form";
import UserField from "discourse/components/user-field";
import WelcomeHeader from "discourse/components/welcome-header";
import lazyHash from "discourse/helpers/lazy-hash";
import valueEntered from "discourse/helpers/value-entered";
import { ajax, updateCsrfToken } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import discourseDebounce from "discourse/lib/debounce";
import escape from "discourse/lib/escape";
import discourseLater from "discourse/lib/later";
import LoginCodeAttempt from "discourse/lib/login-code-attempt";
import PasswordValidationHelper from "discourse/lib/password-validation-helper";
import { applyValueTransformer } from "discourse/lib/transformer";
import { allowsImages } from "discourse/lib/uploads";
import UserFieldsValidationHelper from "discourse/lib/user-fields-validation-helper";
import { emailValid } from "discourse/lib/utilities";
import { getWebauthnCredential } from "discourse/lib/webauthn";
import User, { SECOND_FACTOR_METHODS } from "discourse/models/user";
import DButton from "discourse/ui-kit/d-button";
import DInputTip from "discourse/ui-kit/d-input-tip";
import DOtp from "discourse/ui-kit/d-otp";
import DPasswordField from "discourse/ui-kit/d-password-field";
import DSecondFactorInput from "discourse/ui-kit/d-second-factor-input";
import DTogglePasswordMask from "discourse/ui-kit/d-toggle-password-mask";
import dBoundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import dIcon from "discourse/ui-kit/helpers/d-icon";
import dAutoFocus from "discourse/ui-kit/modifiers/d-auto-focus";
import { i18n } from "discourse-i18n";

const SIGNUP_CONTINUATION_KEY = "email-code-signup-continuation";

export default class CodeLoginForm extends Component {
  @service a11y;
  @service login;
  @service site;
  @service siteSettings;
  @service modal;
  @service sessionStore;

  @tracked
  emailFormData = {
    email: this.args.attempt?.email ?? this.args.initialEmail ?? "",
  };
  @tracked notice;
  @tracked passwordRemovalConfirmationRequired = false;
  @tracked resendCooldown = 0;
  @tracked otpGeneration = 0;
  @tracked canUploadAvatar = false;
  @tracked canEditAvatar = true;
  @tracked pendingAvatar;
  @tracked pendingAvatarUrl;
  @tracked name = "";
  @tracked accountPassword = "";
  @tracked showOptionalPassword = false;
  @tracked maskPassword = true;
  @tracked capsLockOn = false;
  @tracked nameRequired = false;
  @tracked signupToken;
  @tracked nameError;
  @tracked username = "";
  @tracked usernameAvailable = false;
  @tracked usernameChecking = false;
  @tracked usernameError;
  @tracked generatedUsername = false;
  @tracked regenerating = false;
  @tracked avatarTemplate;
  @tracked secondFactorMethod = SECOND_FACTOR_METHODS.TOTP;
  @tracked secondFactorToken;
  @tracked securityKeyCredential;
  @tracked totpEnabled = false;
  @tracked backupCodesEnabled = false;
  @tracked securityKeyRequired = false;
  @tracked securityKeyChallenge;
  @tracked securityKeyAllowedCredentialIds;
  attempt =
    this.args.attempt ??
    associateDestroyableChild(
      this,
      new LoginCodeAttempt(this.args.initialStep)
    );
  code = "";
  passwordValidationHelper = new PasswordValidationHelper(this);
  userFieldsValidationHelper = new UserFieldsValidationHelper({
    getUserFields: () =>
      this.site.get("user_fields")?.filter((f) => f.show_on_signup),
    getAccountPassword: () => this.accountPassword,
    showValidationOnInit: false,
  });
  #passwordRemovalConfirmed = false;
  #cooldownTimer;
  #draftEmail;
  #collectedUserFields = false;
  #generatedUsernameAutoSubmits = 0;
  #usernameCheckSeq = 0;
  #usernameDebounce;
  #followUpStep = tracked(undefined);
  @tracked _signupTrustLevel = 0;

  constructor() {
    super(...arguments);
    if (this.isSignup) {
      this.#restoreSignupContinuation();
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    cancel(this.#cooldownTimer);
    cancel(this.#usernameDebounce);
    this.#usernameCheckSeq++;
    this.#clearPendingAvatarUrl();
  }

  get email() {
    return this.attempt.email ?? this.emailFormData.email;
  }

  get step() {
    return this.#followUpStep.value ?? this.attempt.step;
  }

  get isSignup() {
    return this.args.context === "signup";
  }

  get isInvite() {
    return this.args.context === "invite";
  }

  get isPasswordReset() {
    return this.args.context === "password-reset";
  }

  get isInviteEmailLocked() {
    return this.isInvite && this.args.emailLocked;
  }

  get isEmailStep() {
    return this.step === "email";
  }

  get isCodeStep() {
    return this.step === "code";
  }

  get isSecondFactorStep() {
    return this.step === "second-factor";
  }

  // Whether a second factor other than the security key is available to fall
  // back to (TOTP or backup codes).
  get otherSecondFactorAllowed() {
    return this.totpEnabled || this.backupCodesEnabled;
  }

  get isUserFieldsStep() {
    return this.step === "user-fields";
  }

  get isSignupDetailsStep() {
    return this.step === "signup-details";
  }

  get showOptionalSignupName() {
    return this.site.full_name_visible_in_signup && !this.nameRequired;
  }

  get isAccountDetailsStep() {
    return this.step === "account-details";
  }

  get isPendingApprovalStep() {
    return this.step === "pending-approval";
  }

  get signupDetailsTitle() {
    return i18n(
      this.generatedUsername
        ? "code_login.account_details_title"
        : "code_login.signup_details_title"
    );
  }

  get heading() {
    if (this.isAccountDetailsStep) {
      return {
        title: i18n("code_login.account_details_title"),
        subtitle: i18n("code_login.account_details_instructions"),
      };
    }

    if (this.isPendingApprovalStep) {
      return {
        title: i18n("code_login.pending_approval_title"),
        subtitle: i18n("code_login.pending_approval_instructions"),
      };
    }

    if (!this.isSignup) {
      return null;
    }

    switch (this.step) {
      case "code":
        return {
          title: i18n("code_login.check_your_email"),
          subtitle: this.codeInstructions,
        };
      case "user-fields":
        return {
          title: i18n("code_login.user_fields_title"),
          subtitle: i18n("code_login.user_fields_instructions"),
        };
      case "signup-details":
        return {
          title: this.signupDetailsTitle,
        };
      case "second-factor":
        return { title: i18n("login.second_factor_title"), subtitle: null };
      default:
        return { title: i18n("code_login.signup_title"), subtitle: null };
    }
  }

  get busy() {
    return this.args.loginDisabled || this.attempt.busy;
  }

  get continueDisabled() {
    if (this.busy || this.passwordValidation.failed) {
      return true;
    }
    return !this.usernameAvailable || this.usernameChecking;
  }

  get previewAvatarTemplate() {
    return (
      this.pendingAvatarUrl ||
      this.pendingAvatar?.url ||
      (this.username.trim() ? this.avatarTemplate : null)
    );
  }

  get userFields() {
    return this.userFieldsValidationHelper.userFields;
  }

  get accountEmail() {
    return this.email;
  }

  get accountName() {
    return this.name;
  }

  get accountUsername() {
    return this.username;
  }

  get passwordRequired() {
    return this.accountPassword.length > 0;
  }

  get passwordValidation() {
    return this.passwordValidationHelper.passwordValidation;
  }

  get showPasswordValidation() {
    return this.accountPassword.length > 0 && this.passwordValidation.reason;
  }

  // Re-rendering DOtp with a fresh identity is the only way to clear it
  get otpGenerationArray() {
    return [this.otpGeneration];
  }

  get codeInstructions() {
    if (this.isPasswordReset) {
      return i18n("forgot_password.code_instructions");
    }

    return trustHTML(
      i18n("code_login.code_instructions", { email: escape(this.email) })
    );
  }

  get resendLabel() {
    if (this.resendCooldown > 0) {
      return i18n("code_login.resend_countdown", {
        count: this.resendCooldown,
      });
    }
    return i18n("code_login.resend");
  }

  get resendDisabled() {
    return this.resendCooldown > 0 || this.busy;
  }

  @action
  onDirtyCheck(transition) {
    return !["login", "signup"].includes(transition.to?.name);
  }

  @action
  validateEmail(name, value, { addError }) {
    if (value && !emailValid(value)) {
      addError("email", {
        title: i18n("code_login.email_label"),
        message: i18n("user.email.invalid"),
      });
    }
  }

  @action
  submitEmail(data) {
    return this.#sendCode(data.email.trim());
  }

  @action
  captureEmail(event) {
    this.#draftEmail = event.currentTarget
      .closest(".code-login-form")
      .querySelector('input[type="email"]')?.value;
  }

  @action
  usePassword() {
    this.args.onUsePassword?.(this.#draftEmail ?? this.email);
  }

  @action
  requestCode() {
    return this.#sendCode();
  }

  @action
  async resendCode() {
    if (this.resendDisabled) {
      return;
    }

    if (await this.#sendCode()) {
      this.notice = i18n("code_login.code_resent");
      this.code = "";
      this.otpGeneration++;
    }
  }

  @action
  changeEmail() {
    cancel(this.#cooldownTimer);
    this.emailFormData = { email: this.email };
    this.attempt.changeEmail();
    this.passwordRemovalConfirmationRequired = false;
    this.#passwordRemovalConfirmed = false;
    this.accountPassword = "";
    this.showOptionalPassword = false;
    this.resendCooldown = 0;
    this.code = "";
    this.notice = null;
    this.username = "";
    this.usernameAvailable = false;
    this.usernameError = null;
    this.generatedUsername = false;
    this.#generatedUsernameAutoSubmits = 0;
    this.avatarTemplate = null;
    this.pendingAvatar = null;
    this.#clearPendingAvatarUrl();
    this.otpGeneration++;
    this.#clearSignupContinuation();
    this.#showStep();
    this.args.onChangeEmail?.();
  }

  @action
  codeChanged(value) {
    this.code = value;
    this.attempt.error = null;
  }

  @action
  confirmPasswordRemoval() {
    this.#passwordRemovalConfirmed = true;
    this.verifyCode();
  }

  @action
  async verifyCode(code) {
    if (typeof code === "string") {
      this.code = code;
    }

    if (this.code.length < 6 || this.busy) {
      return;
    }

    this.notice = null;

    const data = {
      email: this.email,
      login_code: this.code,
      timezone: moment.tz.guess(),
    };

    if (this.#passwordRemovalConfirmed) {
      data.confirm_password_removal = true;
    }

    if (this.isInvite) {
      data.invite_key = this.args.inviteKey;
    }

    if (this.isSecondFactorStep) {
      data.second_factor_token =
        this.securityKeyCredential || this.secondFactorToken;
      data.second_factor_method = this.secondFactorMethod;
    }

    if (
      !this.isPasswordReset &&
      (this.#collectedUserFields ||
        this.isUserFieldsStep ||
        this.#prefillUserFields())
    ) {
      data.user_fields = {};
      this.userFields.forEach((f) => (data.user_fields[f.field.id] = f.value));
      if (this.nameRequired) {
        data.name = this.name.trim();
      }
    }

    if (this.isSignupDetailsStep) {
      data.username = this.username.trim();
      if (this.name.trim()) {
        data.name = this.name.trim();
      }
    }
    if (this.isSignup && this.args.signupContext) {
      data.signup_context = this.args.signupContext;
    }

    const result = await this.#verifyRequest(data);

    if (this.isDestroying || !result) {
      return;
    }

    this.passwordRemovalConfirmationRequired =
      !!result.password_removal_required;
    if (this.passwordRemovalConfirmationRequired) {
      this.a11y.announce(i18n("email_login.password_removal_explanation"));
      return;
    }

    if (result.username_required) {
      this.setupSignupDetails(result);
      this.#showStep("signup-details");
      return;
    }

    if (result.username_errors) {
      this.usernameError = result.username_errors.join(" ");
      this.usernameAvailable = false;
      return;
    }

    if (
      (result.user_fields_required || result.name_required) &&
      !this.isUserFieldsStep
    ) {
      this.nameRequired = !!result.name_required;
      this.#showStep("user-fields");
      return;
    }

    if (result.second_factor_required && !this.isSecondFactorStep) {
      this.totpEnabled = result.totp_enabled;
      this.backupCodesEnabled = result.backup_codes_enabled;
      this.securityKeyRequired = result.security_key_required;
      this.securityKeyChallenge = result.challenge;
      this.securityKeyAllowedCredentialIds = result.allowed_credential_ids;
      this.secondFactorMethod = result.security_key_required
        ? SECOND_FACTOR_METHODS.SECURITY_KEY
        : SECOND_FACTOR_METHODS.TOTP;
      this.#showStep("second-factor");
      return;
    }

    if (result.error) {
      if (this.isSecondFactorStep) {
        this.securityKeyCredential = null;
      } else if (this.isCodeStep) {
        this.#passwordRemovalConfirmed = false;
        this.code = "";
        this.otpGeneration++;
      }
      return;
    }

    if (result.signup_details_required) {
      this.#setupSignupContinuation(result);
      this.#showStep("account-details");
      return;
    }

    if (result.pending_approval) {
      this.#clearSignupContinuation();
      this.#showStep();
    }
  }

  @action
  nameChanged(event) {
    this.name = event.target.value;
    this.nameError = null;
  }

  @action
  revealOptionalPassword() {
    this.showOptionalPassword = true;
  }

  @action
  passwordChanged(event) {
    this.accountPassword = event.target.value;
    this.attempt.error = null;
  }

  @action
  togglePasswordMask() {
    this.maskPassword = !this.maskPassword;
  }

  @action
  async submitUserFields() {
    this.userFieldsValidationHelper.validationVisible = true;
    if (this.nameRequired && !this.name.trim()) {
      this.nameError = i18n("user.name.required");
    }
    if (
      this.nameError ||
      this.userFieldsValidationHelper.userFieldsValidation.failed
    ) {
      return;
    }
    this.#collectedUserFields = true;
    return this.verifyCode();
  }

  setupSignupDetails(result) {
    this.username = result.username || "";
    this.generatedUsername = !!result.generated_username;
    this.avatarTemplate = result.avatar_template;
    this._signupTrustLevel = result.trust_level ?? 0;
    this.canUploadAvatar =
      result.can_upload_avatar && allowsImages(false, this.siteSettings);
    this.canEditAvatar = result.can_edit_avatar ?? true;
    if (this.generatedUsername) {
      this.usernameAvailable = !!this.username;
      schedule("afterRender", () => this.#autoCreateGeneratedAccount());
    } else if (this.username) {
      this.checkUsernameAvailability();
    }
  }

  @action
  async regenerateUsername() {
    if (this.regenerating) {
      return;
    }

    this.regenerating = true;
    try {
      const before = this.username;
      // Hold the rolling state for at least one animation cycle so a fast
      // response doesn't cut the dice spin (and the text fade) short.
      const [result] = await Promise.all([
        ajax("/u/random-username.json", {
          headers: { "X-Discourse-Signup-Token": this.signupToken },
        }),
        new Promise((resolve) => discourseLater(resolve, 400)),
      ]);

      // Don't touch state (or fire the availability check) if the component
      // was torn down mid-roll, or clobber a name the user typed while the
      // request was in flight.
      if (this.isDestroying || this.username !== before) {
        return;
      }

      this.username = result.username;
      this.avatarTemplate = result.avatar_template;
      this.usernameError = null;
      this.usernameAvailable = false;
      await this.checkUsernameAvailability();
    } catch (e) {
      if (!this.isDestroying) {
        popupAjaxError(e);
      }
    } finally {
      if (!this.isDestroying) {
        this.regenerating = false;
      }
    }
  }

  @action
  usernameChanged(event) {
    this.username = event.target.value;
    this.usernameAvailable = false;
    this.usernameError = null;
    this.avatarTemplate = null;
    cancel(this.#usernameDebounce);
    this.#usernameDebounce = discourseDebounce(
      this,
      this.checkUsernameAvailability,
      350
    );
  }

  async checkUsernameAvailability() {
    if (this.isDestroying) {
      return;
    }

    const username = this.username?.trim();
    if (!username) {
      this.usernameAvailable = false;
      this.usernameError = null;
      return;
    }

    // Ignore responses that arrive out of order behind a newer check.
    const seq = ++this.#usernameCheckSeq;
    this.usernameChecking = true;
    try {
      const result = await User.checkUsername(username, this.email);

      if (
        this.isDestroying ||
        seq !== this.#usernameCheckSeq ||
        username !== this.username.trim()
      ) {
        return;
      }

      if (result.available) {
        this.usernameAvailable = true;
        this.usernameError = null;
        if (result.avatar_template) {
          this.avatarTemplate = result.avatar_template;
        }
      } else {
        this.usernameAvailable = false;
        this.usernameError =
          result.errors?.join(" ") ||
          (result.suggestion
            ? i18n("code_login.username_unavailable", {
                suggestion: result.suggestion,
              })
            : i18n("code_login.username_taken"));
      }
    } catch {
      if (!this.isDestroying && seq === this.#usernameCheckSeq) {
        this.usernameAvailable = false;
      }
    } finally {
      if (!this.isDestroying && seq === this.#usernameCheckSeq) {
        this.usernameChecking = false;
      }
    }
  }

  @action
  changeAvatar() {
    this.modal.show(AvatarSelectorModal, {
      model: {
        deferSave: true,
        avatarTemplate: this.avatarTemplate,
        canUploadAvatar: this.canUploadAvatar,
        trustLevel: this._signupTrustLevel,
        selection: this.pendingAvatar,
        onSelect: this.selectPendingAvatar,
      },
    });
  }

  @action
  selectPendingAvatar(selection) {
    this.#clearPendingAvatarUrl();
    this.pendingAvatar = selection;
    if (selection?.file) {
      this.pendingAvatarUrl = URL.createObjectURL(selection.file);
    }
  }

  @action
  async submitAccountDetails() {
    this.userFieldsValidationHelper.validationVisible = true;
    if (this.site.full_name_required_for_signup && !this.name.trim()) {
      this.nameError = i18n("user.name.required");
    }
    if (
      this.continueDisabled ||
      this.nameError ||
      this.userFieldsValidationHelper.userFieldsValidation.failed
    ) {
      return;
    }

    const data = {
      signup_token: this.signupToken,
      username: this.username.trim(),
      user_fields: {},
    };
    if (this.site.full_name_visible_in_signup) {
      data.name = this.name.trim();
    }
    if (this.accountPassword) {
      data.password = this.accountPassword;
    }
    this.userFields.forEach((field) => {
      data.user_fields[field.field.id] = field.value;
    });

    const sessionStore = this.sessionStore;
    const result = await this.#verifyRequest(data);
    if (
      result?.pending_approval &&
      sessionStore.getObject(SIGNUP_CONTINUATION_KEY)?.signupToken ===
        data.signup_token
    ) {
      sessionStore.remove(SIGNUP_CONTINUATION_KEY);
    }
    if (this.isDestroying || !result) {
      return;
    }

    if (result.pending_approval) {
      this.accountPassword = "";
      this.signupToken = null;
      this.#showStep();
    } else if (result.password_error && this.accountPassword) {
      this.passwordValidationHelper.rejectedPasswords.push(
        this.accountPassword
      );
      this.passwordValidationHelper.rejectedPasswordsMessages.set(
        this.accountPassword,
        result.password_error
      );
    }
  }

  @action
  async continueAfterSignup() {
    if (!this.continueDisabled) {
      await this.verifyCode();
    }
  }

  @action
  submitSecondFactor() {
    this.securityKeyCredential = null;
    return this.verifyCode();
  }

  @action
  secondFactorTokenChanged(value) {
    this.secondFactorToken = value;
    this.attempt.error = null;
  }

  @action
  setShowSecurityKey(value) {
    this.securityKeyRequired = value;
  }

  @action
  setSecondFactorMethod(value) {
    this.secondFactorMethod = value;
  }

  @action
  setSecondFactorToken(value) {
    this.secondFactorToken = value;
  }

  @action
  authenticateSecurityKey() {
    getWebauthnCredential(
      this.securityKeyChallenge,
      this.securityKeyAllowedCredentialIds,
      (credentialData) => {
        this.securityKeyCredential = credentialData;
        this.verifyCode();
      },
      (errorMessage) => {
        this.attempt.error = errorMessage;
      }
    );
  }

  @action
  startResendCooldown() {
    cancel(this.#cooldownTimer);
    this.resendCooldown = Math.max(
      0,
      Math.ceil((this.attempt.resendAvailableAt - Date.now()) / 1000)
    );
    this.#tickCooldown();
  }

  async #sendCode(email = this.email) {
    if (this.busy) {
      return false;
    }

    this.notice = null;
    try {
      const sent = await this.attempt.send(email, this.args);
      if (!sent || this.isDestroying) {
        return false;
      }

      this.passwordRemovalConfirmationRequired = false;
      this.#passwordRemovalConfirmed = false;
      this.#showStep();
      return true;
    } catch (e) {
      popupAjaxError(e);
      return false;
    }
  }

  #tickCooldown() {
    if (this.resendCooldown <= 0) {
      return;
    }

    this.#cooldownTimer = discourseLater(() => {
      this.resendCooldown -= 1;
      this.#tickCooldown();
    }, 1000);
  }

  #showStep(followUpStep) {
    this.#followUpStep.value = followUpStep;
    this.args.onStepChange?.(this.step);
  }

  #autoCreateGeneratedAccount() {
    if (
      this.isDestroying ||
      !this.generatedUsername ||
      !this.isSignupDetailsStep ||
      !applyValueTransformer("code-login-auto-create-account", true, {
        context: this.args.context,
        generatedUsername: true,
      })
    ) {
      return;
    }

    if (this.#generatedUsernameAutoSubmits >= 2) {
      this.generatedUsername = false;
      this.checkUsernameAvailability();
      return;
    }

    this.#generatedUsernameAutoSubmits++;
    this.verifyCode();
  }

  #setupSignupContinuation(result) {
    this.signupToken = result.signup_token;
    this.username = result.username || "";
    this.usernameAvailable = false;
    this.usernameError = null;
    this.nameRequired = this.site.full_name_required_for_signup;

    this.sessionStore.setObject({
      key: SIGNUP_CONTINUATION_KEY,
      value: {
        email: this.email,
        expiresAt: Date.now() + result.expires_in * 1000,
        signupToken: this.signupToken,
        username: this.username,
      },
    });

    if (this.username) {
      this.checkUsernameAvailability();
    }
  }

  #restoreSignupContinuation() {
    const continuation = this.sessionStore.getObject(SIGNUP_CONTINUATION_KEY);
    if (
      !continuation?.email ||
      !continuation.signupToken ||
      !continuation.expiresAt ||
      continuation.expiresAt <= Date.now()
    ) {
      this.#clearSignupContinuation();
      return;
    }

    this.emailFormData = { email: continuation.email };
    this.signupToken = continuation.signupToken;
    this.username = continuation.username || "";
    this.nameRequired = this.site.full_name_required_for_signup;
    this.#followUpStep.value = "account-details";
    schedule("afterRender", () => {
      if (!this.isDestroying) {
        this.args.onStepChange?.(this.step);
      }
    });
    if (this.username) {
      this.checkUsernameAvailability();
    }
  }

  #clearSignupContinuation() {
    this.signupToken = null;
    this.sessionStore.remove(SIGNUP_CONTINUATION_KEY);
  }

  #clearPendingAvatarUrl() {
    if (this.pendingAvatarUrl) {
      URL.revokeObjectURL(this.pendingAvatarUrl);
      this.pendingAvatarUrl = null;
    }
  }

  #verifyRequest(data) {
    return this.attempt.verify(data, {
      context: this.args.context,
      createAccount:
        this.isAccountDetailsStep ||
        (this.isSignupDetailsStep && !this.isInvite),
      readOnlyLoginMessage: this.login.readOnlyLoginMessage,
      saveAvatar: (result) => {
        if (!this.isDestroying) {
          return this.#savePendingAvatar(result);
        }
      },
    });
  }

  async #savePendingAvatar(result) {
    const selection = this.pendingAvatar;
    if (!selection) {
      return;
    }

    try {
      const user = User.create({
        id: result.user.id,
        username: result.user.username,
      });
      await updateCsrfToken();
      if (selection.file && result.can_upload_avatar) {
        const data = new FormData();
        data.append("type", "avatar");
        data.append("user_id", user.id);
        data.append("files[]", selection.file);
        const upload = await ajax("/uploads.json", {
          type: "POST",
          data,
          processData: false,
          contentType: false,
          timeout: 30000,
          ignoreUnsent: false,
        });
        if (upload?.id) {
          await user.pickAvatar(upload.id, "custom");
        }
      } else if (selection.url) {
        await user.selectAvatar(selection.url);
      }
    } catch {
      // Avatar customization must not block an account that was successfully created.
    }
  }

  // A signup flow can gather the required signup fields before the code is
  // verified — a themed landing page that asks for them up front, say. Taking
  // those answers here lets the extra step be skipped entirely.
  //
  // Returns whether they can be submitted along with the code. The server
  // reads any `user_fields` it receives as the complete answer, so a partial
  // set would fail the signup outright rather than prompting for the rest:
  // hold them back unless every required field ends up answered.
  #prefillUserFields() {
    const values = applyValueTransformer(
      "code-login-user-field-values",
      {},
      { signup: this.isSignup }
    );

    if (!values || Object.keys(values).length === 0) {
      return false;
    }

    let prefilled = false;

    this.userFields.forEach((f) => {
      const value = values[f.field.id];

      if (value !== undefined) {
        f.value = value;
        prefilled = true;
      }
    });

    return (
      prefilled &&
      this.userFields.every(
        (f) => !f.field.required || (f.value && f.value !== "false")
      )
    );
  }

  <template>
    <div class="code-login-form">
      {{#if this.heading}}
        {{! Plugins can replace this via the signup-heading outlet. }}
        <PluginOutlet
          @name="signup-heading"
          @outletArgs={{lazyHash
            step=this.step
            context=@context
            title=this.heading.title
            subtitle=this.heading.subtitle
          }}
        >
          <WelcomeHeader
            id="create-account-title"
            @header={{this.heading.title}}
          >
            {{#if this.heading.subtitle}}
              <p class="login-subheader">{{this.heading.subtitle}}</p>
            {{/if}}
          </WelcomeHeader>
        </PluginOutlet>
      {{/if}}

      {{#unless this.isEmailStep}}
        {{! Steps replace each other in the DOM, so without this hidden field
        password managers lose track of which account is authenticating once
        the email input unmounts. }}
        <input
          aria-hidden="true"
          autocomplete="username"
          class="code-login-form__hidden-email sr-only"
          name="email"
          readonly={{true}}
          tabindex="-1"
          type="email"
          value={{this.email}}
        />
      {{/unless}}

      {{#if this.passwordRemovalConfirmationRequired}}
        <p class="code-login-form__password-removal">
          {{i18n "email_login.password_removal_explanation"}}
        </p>
        {{#if this.attempt.error}}
          <p
            class="code-login-form__error"
            role="alert"
          >{{this.attempt.error}}</p>
        {{/if}}
        <DButton
          class="btn-primary code-login-form__confirm-password-removal"
          @action={{this.confirmPasswordRemoval}}
          @isLoading={{this.attempt.verifying}}
          @label="email_login.confirm_password_removal"
          {{dAutoFocus}}
        />
        {{#unless this.isInviteEmailLocked}}
          <DButton
            class="btn-flat code-login-form__change-email"
            @action={{this.changeEmail}}
            @disabled={{this.busy}}
            @label="code_login.use_different_email"
          />
        {{/unless}}
      {{else if this.isEmailStep}}
        {{#if this.isInviteEmailLocked}}
          <div class="code-login-form__email-step">
            <p class="code-login-form__instructions">
              {{i18n "invites.code_instructions" email=this.email}}
            </p>
            <DButton
              class="btn-primary code-login-form__continue"
              @action={{this.requestCode}}
              @isLoading={{this.attempt.sending}}
              @label="invites.send_code"
            />
            {{#if this.attempt.error}}
              <div class="code-login-form__error" role="alert">
                {{this.attempt.error}}
              </div>
            {{/if}}
          </div>
        {{else}}
          {{#if this.isSignup}}
            <p class="code-login-form__instructions">
              {{i18n "code_login.signup_email_instructions"}}
            </p>
          {{/if}}

          <Form
            class="code-login-form__email-step"
            @data={{this.emailFormData}}
            @onDirtyCheck={{this.onDirtyCheck}}
            @onSubmit={{this.submitEmail}}
            as |form|
          >
            <form.Field
              @format="full"
              @name="email"
              @title={{i18n "code_login.email_label"}}
              @type="input-email"
              @validate={{this.validateEmail}}
              @validation="required"
              as |field|
            >
              <field.Control
                autocomplete="username"
                autofocus="autofocus"
                class={{if field.value "value-entered"}}
                readonly={{this.busy}}
              />
            </form.Field>

            {{! Lets a signup flow add its own fields to this form — an agreement
            it needs accepted before the account exists, say — so they are
            validated and submitted together with the email. }}
            <PluginOutlet
              @name="code-login-email-step-fields"
              @outletArgs={{lazyHash form=form context=@context}}
            />

            {{#if this.attempt.error}}
              <div
                aria-live="polite"
                class="code-login-form__error"
                role="alert"
              >
                {{this.attempt.error}}
              </div>
            {{/if}}

            <div class="code-login-form__email-actions">
              <form.Submit
                class="btn-primary code-login-form__continue"
                @disabled={{this.busy}}
                @label="code_login.continue_button"
              />

              {{#if @onUsePassword}}
                <DButton
                  class="btn-flat code-login-form__password-toggle"
                  @action={{this.usePassword}}
                  @label={{or
                    @usePasswordLabel
                    "code_login.use_password_instead"
                  }}
                  {{on "click" this.captureEmail}}
                />
              {{/if}}
            </div>
          </Form>
        {{/if}}
      {{else if this.isCodeStep}}
        <div
          class="code-login-form__code-step"
          {{didInsert this.startResendCooldown}}
          {{didUpdate this.startResendCooldown this.attempt.resendAvailableAt}}
        >
          {{#unless this.isSignup}}
            <h2 class="code-login-form__title">
              {{i18n "code_login.check_your_email"}}
            </h2>
            <p class="code-login-form__instructions">
              {{this.codeInstructions}}
            </p>
          {{/unless}}

          {{#each this.otpGenerationArray as |generation|}}
            <DOtp
              disabled={{this.busy}}
              id="code-login-otp-{{generation}}"
              @onChange={{this.codeChanged}}
              @onFill={{this.verifyCode}}
            />
          {{/each}}

          <div aria-live="polite" class="code-login-form__error" role="alert">
            {{this.attempt.error}}
          </div>

          {{#if this.notice}}
            <p aria-live="polite" class="code-login-form__notice">
              {{this.notice}}
            </p>
          {{/if}}

          <DButton
            class="btn-primary code-login-form__verify"
            type="submit"
            @action={{this.verifyCode}}
            @disabled={{this.busy}}
            @isLoading={{or @loginDisabled this.attempt.verifying}}
            @label="code_login.verify_button"
          />

          <div class="code-login-form__actions">
            <DButton
              class="btn-flat code-login-form__resend"
              @action={{this.resendCode}}
              @disabled={{this.resendDisabled}}
              @translatedLabel={{this.resendLabel}}
            />
            {{#unless this.isInviteEmailLocked}}
              <DButton
                class="btn-flat code-login-form__change-email"
                @action={{this.changeEmail}}
                @disabled={{this.busy}}
                @label="code_login.use_different_email"
              />
            {{/unless}}
          </div>
        </div>
      {{else if this.isAccountDetailsStep}}
        <div class="code-login-form__account-details-step">
          <div
            class="code-login-form__account-fields
              {{if
                this.siteSettings.enable_random_usernames
                '--with-username-generator'
              }}"
          >
            <CodeLoginUsernameField
              @autocomplete="username"
              @error={{this.usernameError}}
              @onInput={{this.usernameChanged}}
              @onRegenerate={{this.regenerateUsername}}
              @regenerating={{this.regenerating}}
              @value={{this.username}}
            />

            {{#if this.site.full_name_visible_in_signup}}
              <CodeLoginNameField
                @error={{this.nameError}}
                @onInput={{this.nameChanged}}
                @required={{this.nameRequired}}
                @value={{this.name}}
              />
            {{/if}}

            {{#if this.showOptionalPassword}}
              <div
                class="input-group create-account__password code-login-form__password-field"
              >
                <DPasswordField
                  aria-describedby="password-validation password-validation-more-info"
                  aria-invalid={{this.passwordValidation.failed}}
                  autocomplete="new-password"
                  id="new-account-password"
                  type={{if this.maskPassword "password" "text"}}
                  @capsLockOn={{this.capsLockOn}}
                  @value={{this.accountPassword}}
                  {{on "input" this.passwordChanged}}
                />
                <label class="alt-placeholder" for="new-account-password">
                  {{i18n "user.password.title"}}
                </label>
                <DTogglePasswordMask
                  @maskPassword={{this.maskPassword}}
                  @togglePasswordMask={{this.togglePasswordMask}}
                />
                <div class="create-account__password-info">
                  <div class="create-account__password-tip-validation">
                    {{#if this.showPasswordValidation}}
                      <DInputTip
                        id="password-validation"
                        @validation={{this.passwordValidation}}
                      />
                    {{else if
                      this.siteSettings.show_signup_form_password_instructions
                    }}
                      <span
                        class="more-info"
                        id="password-validation-more-info"
                      >
                        {{this.passwordValidationHelper.passwordInstructions}}
                      </span>
                    {{/if}}
                    <div
                      class="caps-lock-warning
                        {{unless this.capsLockOn 'hidden'}}"
                    >
                      {{dIcon "triangle-exclamation"}}
                      {{i18n "login.caps_lock_warning"}}
                    </div>
                  </div>
                </div>
              </div>
            {{else}}
              <DButton
                class="btn-link code-login-form__create-password"
                @action={{this.revealOptionalPassword}}
                @label="code_login.create_password_optional"
              />
            {{/if}}

          </div>
          <div class="user-fields">
            {{#each this.userFields as |f|}}
              <div class="input-group">
                <UserField
                  class={{valueEntered f.value}}
                  @field={{f.field}}
                  @validation={{f.validation}}
                  @value={{f.value}}
                />
              </div>
            {{/each}}
          </div>

          <PluginOutlet
            @name="code-login-after-code"
            @outletArgs={{lazyHash context=@context}}
          />

          <div aria-live="polite" class="code-login-form__error" role="alert">
            {{this.attempt.error}}
          </div>

          <div class="code-login-form__actions">
            <DButton
              class="btn-primary code-login-form__submit-approval"
              @action={{this.submitAccountDetails}}
              @disabled={{this.continueDisabled}}
              @isLoading={{this.attempt.verifying}}
              @label="code_login.submit_for_approval"
            />
          </div>
        </div>
      {{else if this.isPendingApprovalStep}}
        <div class="code-login-form__pending-approval-step" role="status"></div>
      {{else if this.isSignupDetailsStep}}
        <div class="code-login-form__signup-details-step">
          {{#unless this.isSignup}}
            <h2 class="code-login-form__title">
              {{this.signupDetailsTitle}}
            </h2>
          {{/unless}}

          {{#unless this.generatedUsername}}
            <div class="code-login-form__new-account">
              <button
                aria-label={{i18n "code_login.change_avatar"}}
                class="code-login-form__avatar"
                disabled={{or this.attempt.verifying (not this.canEditAvatar)}}
                title={{if
                  this.canEditAvatar
                  (i18n "code_login.change_avatar")
                }}
                type="button"
                {{on "click" this.changeAvatar}}
              >
                {{#if this.previewAvatarTemplate}}
                  {{dBoundAvatarTemplate this.previewAvatarTemplate "huge"}}
                {{else}}
                  <span class="code-login-form__avatar-placeholder">
                    {{dIcon "user"}}
                  </span>
                {{/if}}
                {{#if this.canEditAvatar}}
                  <span class="code-login-form__avatar-edit">
                    {{dIcon "pencil"}}
                  </span>
                {{/if}}
              </button>

              <CodeLoginUsernameField
                @autocomplete="off"
                @disabled={{this.attempt.verifying}}
                @error={{this.usernameError}}
                @onInput={{this.usernameChanged}}
                @onRegenerate={{this.regenerateUsername}}
                @regenerating={{this.regenerating}}
                @value={{this.username}}
              />
            </div>

            {{#if this.showOptionalSignupName}}
              <CodeLoginNameField
                @error={{this.nameError}}
                @onInput={{this.nameChanged}}
                @value={{this.name}}
              />
            {{/if}}
          {{/unless}}

          {{#unless this.isInvite}}
            <PluginOutlet
              @name="code-login-after-code"
              @outletArgs={{lazyHash context=@context}}
            />
          {{/unless}}

          {{#if this.attempt.error}}
            <p
              class="code-login-form__error"
              role="alert"
            >{{this.attempt.error}}</p>
          {{/if}}

          <DButton
            class="btn-large btn-primary code-login-form__continue-to-site"
            @action={{this.continueAfterSignup}}
            @disabled={{this.continueDisabled}}
            @isLoading={{this.attempt.verifying}}
            @label="code_login.account_ready_continue"
          />
        </div>
      {{else if this.isUserFieldsStep}}
        <div class="code-login-form__user-fields-step">
          {{#unless this.isSignup}}
            <h2 class="code-login-form__title">
              {{i18n "code_login.user_fields_title"}}
            </h2>
            <p class="code-login-form__instructions">
              {{i18n "code_login.user_fields_instructions"}}
            </p>
          {{/unless}}

          {{#if this.nameRequired}}
            <CodeLoginNameField
              @error={{this.nameError}}
              @onInput={{this.nameChanged}}
              @required={{true}}
              @value={{this.name}}
            />
          {{/if}}

          <div class="user-fields">
            {{#each this.userFields as |f|}}
              <div class="input-group">
                <UserField
                  class={{valueEntered f.value}}
                  @field={{f.field}}
                  @validation={{f.validation}}
                  @value={{f.value}}
                />
              </div>
            {{/each}}
          </div>

          <div aria-live="polite" class="code-login-form__error" role="alert">
            {{this.attempt.error}}
          </div>

          <DButton
            class="btn-primary code-login-form__verify"
            type="submit"
            @action={{this.submitUserFields}}
            @isLoading={{this.attempt.verifying}}
            @label="code_login.continue_button"
          />
        </div>
      {{else}}
        <div class="code-login-form__second-factor-step">
          {{#if this.attempt.error}}
            <div class="code-login-form__error" role="alert">
              {{this.attempt.error}}
            </div>
          {{/if}}

          {{#if this.securityKeyRequired}}
            <SecurityKeyForm
              @action={{this.authenticateSecurityKey}}
              @backupEnabled={{this.backupCodesEnabled}}
              @otherMethodAllowed={{this.otherSecondFactorAllowed}}
              @setSecondFactorMethod={{this.setSecondFactorMethod}}
              @setShowSecurityKey={{this.setShowSecurityKey}}
              @totpEnabled={{this.totpEnabled}}
            />
          {{else}}
            <SecondFactorForm
              @backupEnabled={{this.backupCodesEnabled}}
              @isLogin={{true}}
              @secondFactorMethod={{this.secondFactorMethod}}
              @setSecondFactorMethod={{this.setSecondFactorMethod}}
              @setSecondFactorToken={{this.setSecondFactorToken}}
              @totpEnabled={{this.totpEnabled}}
            >
              <DSecondFactorInput
                value={{this.secondFactorToken}}
                @onChange={{this.secondFactorTokenChanged}}
                @secondFactorMethod={{this.secondFactorMethod}}
              />
            </SecondFactorForm>

            <DButton
              class="btn-primary code-login-form__verify"
              type="submit"
              @action={{this.submitSecondFactor}}
              @isLoading={{this.attempt.verifying}}
              @label="email_login.confirm_button"
            />
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
