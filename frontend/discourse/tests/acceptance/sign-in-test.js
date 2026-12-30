import {
  click,
  fillIn,
  find,
  settled,
  triggerKeyEvent,
  visit,
  waitUntil,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import DiscourseURL from "discourse/lib/url";
import { SECOND_FACTOR_METHODS } from "discourse/models/user";
import pretender, {
  parsePostData,
  response,
} from "discourse/tests/helpers/create-pretender";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function sessionRequests() {
  return pretender.handledRequests.filter(
    ({ method, url }) => method === "POST" && url.endsWith("/session")
  );
}

acceptance("Signing In - clearing password errors", function (needs) {
  needs.settings({
    enable_local_logins_via_code: true,
    enable_local_logins_via_email: true,
  });

  test("clears the password error when starting password reset", async function (assert) {
    await visit("/login");
    await fillIn("#login-account-name", "eviltrout@example.com");
    await fillIn("#login-account-password", "incorrect");
    await click("#login-button");
    assert
      .dom(".login-fullpage .alert-error")
      .exists("shows the password error");

    await click("#forgot-password-link");

    assert.dom(".forgot-password-modal").exists("opens password reset");
    assert
      .dom(".login-fullpage .alert-error")
      .doesNotExist("clears the password error when opening password reset");

    await click(".forgot-password-modal .modal-close");
    assert.dom(".forgot-password-modal").doesNotExist("closes password reset");
    assert
      .dom(".login-fullpage .alert-error")
      .doesNotExist(
        "keeps the password error cleared after closing password reset"
      );
  });

  test("clears the password error when switching to email code login", async function (assert) {
    await visit("/login");
    await fillIn("#login-account-name", "eviltrout@example.com");
    await fillIn("#login-account-password", "incorrect");
    await click("#login-button");
    assert
      .dom(".login-fullpage .alert-error")
      .exists("shows the password error");

    await click("#one-time-code-link");

    assert.dom(".code-login-form").exists("shows email code login");
    assert
      .dom(".login-fullpage .alert-error")
      .doesNotExist(
        "clears the password error when switching to email code login"
      );
  });

  test("announces failed login errors assertively, including repeated attempts", async function (assert) {
    await visit("/login");
    const a11y = this.owner.lookup("service:a11y");
    const announced = () =>
      a11y.announcementHistory.map(({ text, type }) => ({ text, type }));

    await click("#login-button");
    await click("#login-button");

    const blankMessage = i18n("login.blank_username_or_password");
    assert.deepEqual(
      announced(),
      [
        { text: blankMessage, type: "assertive" },
        { text: blankMessage, type: "assertive" },
      ],
      "announces blank-field validation errors on every attempt"
    );

    await fillIn("#login-account-name", "eviltrout@example.com");
    await fillIn("#login-account-password", "incorrect");
    await click("#login-button");
    await click("#login-button");

    const serverMessage = find(
      ".login-fullpage .alert-error"
    ).textContent.trim();
    assert.deepEqual(
      announced(),
      [
        { text: blankMessage, type: "assertive" },
        { text: blankMessage, type: "assertive" },
        { text: serverMessage, type: "assertive" },
        { text: serverMessage, type: "assertive" },
      ],
      "announces repeated server login errors on every attempt"
    );
  });
});

acceptance("Signing In", function (needs) {
  needs.settings({ enable_local_logins_via_code: false });

  test("email-link sign-in selects a backup code when it is the only remaining factor", async function (assert) {
    const path = "/session/email-login/example";
    pretender.get(`${path}.json`, () =>
      response({
        can_login: true,
        token: "example",
        second_factor_required: true,
        backup_codes_enabled: true,
        totp_enabled: false,
      })
    );
    pretender.post(path, (request) => {
      assert.strictEqual(
        Number(parsePostData(request.requestBody).second_factor_method),
        SECOND_FACTOR_METHODS.BACKUP_CODE,
        "submits the backup code method"
      );
      return response({ success: true });
    });
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    await visit(path);
    const input = find(".email-login input.second-factor-token-input");
    await fillIn(input, "a".repeat(32));
    assert.true(input.checkValidity(), "accepts a full-length recovery code");
    await click(".email-login button[type='submit']");
    assert.true(redirect.calledOnceWithExactly("/"), "redirects home");
  });

  test("submits username credentials with the login button", async function (assert) {
    await visit("/login");

    assert
      .dom("#login-account-name")
      .hasAttribute("type", "text", "accepts usernames")
      .hasAttribute("inputmode", "email", "uses an email-friendly keyboard");
    assert
      .dom("#login-button")
      .hasAttribute("type", "submit", "is a native submit button")
      .hasAttribute("form", "login-form", "submits the login form");

    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "incorrect");
    await click("#login-button");

    const requests = sessionRequests();
    assert.strictEqual(requests.length, 1, "sends one login request");
    assert.strictEqual(
      parsePostData(requests[0].requestBody).login,
      "eviltrout",
      "submits the username"
    );
    assert.dom(".code-login-form").doesNotExist("keeps the password flow");
  });

  test("submits email credentials once when pressing Enter", async function (assert) {
    await visit("/login");
    await fillIn("#login-account-name", "eviltrout@example.com");
    await fillIn("#login-account-password", "incorrect");

    await triggerKeyEvent("#login-account-password", "keydown", "Enter");
    // Synthetic key events do not perform the browser's default form submission.
    find("#login-form").requestSubmit();
    await settled();

    const requests = sessionRequests();
    assert.strictEqual(requests.length, 1, "sends one login request");
    assert.strictEqual(
      parsePostData(requests[0].requestBody).login,
      "eviltrout@example.com",
      "submits the email address"
    );
    assert.dom(".code-login-form").doesNotExist("keeps the password flow");
  });

  test("sign in", async function (assert) {
    await visit("/");
    await click("header .login-button");
    assert.dom(".login-fullpage").exists("shows the login modal");

    // Test invalid password first
    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "incorrect");
    await click(".login-fullpage .btn-primary");
    assert.dom(".alert-error").exists("displays the login error");
    assert
      .dom(".login-fullpage .btn-primary")
      .isEnabled("enables the login button");

    // Test password unmasking
    assert
      .dom("#login-account-password[type='password']")
      .exists("password is masked by default");
    await click(".toggle-password-mask");
    assert
      .dom("#login-account-password[type='text']")
      .exists("password is unmasked after toggle is clicked");

    // Use the correct password
    await fillIn("#login-account-password", "correct");
    await click(".login-fullpage .btn-primary");
    assert
      .dom(".login-fullpage .btn-primary")
      .isDisabled("disables the login button");
  });

  test("sign in - not activated", async function (assert) {
    await visit("/");
    await click("header .login-button");
    assert.dom(".login-fullpage").exists("shows the login modal");

    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "not-activated");
    await click(".login-fullpage .btn-primary");
    assert
      .dom(".d-modal__body b")
      .hasText("<small>eviltrout@example.com</small>");
    assert
      .dom(".d-modal__body small")
      .doesNotExist("escapes the email address");

    await click(".d-modal__footer button.resend");
    assert
      .dom(".d-modal__body b")
      .hasText("<small>current@example.com</small>");
    assert
      .dom(".d-modal__body small")
      .doesNotExist("escapes the email address");
  });

  test("sign in - not activated - edit email", async function (assert) {
    await visit("/");
    await click("header .login-button");
    assert.dom(".login-fullpage").exists("shows the login page");

    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "not-activated-edit");
    await click(".login-fullpage .btn-primary");

    await click(".d-modal__footer button.edit-email");
    assert.dom(".activate-new-email").hasValue("current@example.com");
    assert.dom(".d-modal__footer .btn-primary").isDisabled("must change email");

    await fillIn(".activate-new-email", "different@example.com");
    assert.dom(".d-modal__footer .btn-primary").isNotDisabled();

    await click(".d-modal__footer .btn-primary");
    assert.dom(".d-modal__body b").hasText("different@example.com");
  });

  test("second factor", async function (assert) {
    await visit("/");
    await click("header .login-button");

    assert.dom(".login-fullpage").exists("shows the login page");

    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "need-second-factor");
    await click(".login-fullpage .btn-primary");

    assert
      .dom("#credentials")
      .isNotVisible("hides the username and password prompt");
    assert.dom("#second-factor").isVisible("displays the second factor prompt");

    assert
      .dom(".login-fullpage .btn-primary")
      .isEnabled("enables the login button");

    await fillIn("#login-second-factor", "123456");

    assert
      .dom(".login-fullpage .btn-primary")
      .isDisabled("disables the login button");
  });

  test("security key", async function (assert) {
    await visit("/");
    await click("header .login-button");

    assert.dom(".login-fullpage").exists("shows the login page");

    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "need-security-key");
    await click(".login-fullpage .btn-primary");

    assert
      .dom("#credentials")
      .isNotVisible("hides the username and password prompt");
    assert
      .dom("#login-second-factor")
      .isNotVisible("does not display the second factor prompt");
    assert.dom("#security-key").isVisible("shows the security key prompt");
    assert.dom("#login-button").isNotVisible("hides the login button");
  });

  test("second factor backup - valid token", async function (assert) {
    await visit("/");
    await click("header .login-button");
    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "need-second-factor");
    await click(".login-fullpage .btn-primary");
    await click(".login-fullpage .toggle-second-factor-method");
    await fillIn("#login-second-factor", "123456");
    await click(".login-fullpage .btn-primary");

    assert.dom(".login-fullpage .btn-primary").isDisabled();
  });

  test("second factor backup - invalid token", async function (assert) {
    await visit("/");
    await click("header .login-button");
    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "need-second-factor");
    await click(".login-fullpage .btn-primary");
    await click(".login-fullpage .toggle-second-factor-method");
    await fillIn("#login-second-factor", "something");
    await click(".login-fullpage .btn-primary");

    assert
      .dom(".alert-error")
      .exists("shows an error when the code is invalid");
  });
});

acceptance("Signing In with code", function (needs) {
  needs.settings({ enable_local_logins_via_code: true });

  test("passkey authentication blocks password and code login until failure", async function (assert) {
    this.siteSettings.enable_passkeys = true;
    const buffer = new ArrayBuffer(1);
    sinon
      .stub(navigator.credentials, "get")
      .resolves({
        rawId: buffer,
        response: {
          signature: buffer,
          clientDataJSON: buffer,
          authenticatorData: buffer,
          userHandle: buffer,
        },
      })
      .withArgs(sinon.match({ mediation: "conditional" }))
      .rejects(new DOMException("Cancelled", "AbortError"));

    let finishAuthentication;
    pretender.post("/session/passkey/auth.json", async () => {
      await new Promise((resolve) => (finishAuthentication = resolve));
      return response({ error: "Passkey rejected" });
    });

    await visit("/login");
    const login = click(".passkey-login-button");
    await waitUntil(() => finishAuthentication);
    assert.dom("#login-button").isDisabled("blocks password login");
    assert
      .dom("#one-time-code-link")
      .hasAttribute("aria-disabled", "true", "blocks code login");

    finishAuthentication();
    await login;
    assert.dom("#login-button").isEnabled("allows password login again");
    assert
      .dom("#one-time-code-link")
      .doesNotHaveAttribute("aria-disabled", "allows code login again");
  });

  test("successful code verification keeps sign-ins disabled during redirect", async function (assert) {
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    pretender.post("/session/login-code", () => response({ success: "OK" }));
    pretender.post("/session/login-code/verify", () =>
      response({ user: { id: 1 }, redirect_url: "/latest" })
    );

    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "person@example.com");
    await click(".code-login-form__continue");
    await fillIn(".d-otp-input", "123456");

    assert.true(
      redirect.calledOnceWithExactly("/latest"),
      "starts redirecting"
    );
    assert.dom(".code-login-form__verify").isDisabled("blocks another code");
    assert
      .dom("#login-buttons .btn-social")
      .isDisabled("blocks other sign-ins");
  });

  test("defaults to password login and offers code login", async function (assert) {
    await visit("/login");

    assert.dom("#login-form").exists("shows the password form");
    assert.dom(".code-login-form").doesNotExist("does not open code login");
    assert.dom("#one-time-code-link").exists("offers code login");

    await fillIn("#login-account-name", "person@example.com");
    await click("#one-time-code-link");

    assert.dom(".code-login-form").exists("opens code login explicitly");
    assert
      .dom(".login-title")
      .hasText(i18n("code_login.login_title"), "identifies code login");
    assert
      .dom(".code-login-form__email-step input")
      .hasValue("person@example.com", "preserves the entered email");
    assert
      .dom("#login-buttons .btn-social")
      .isVisible("keeps external login methods accessible");

    await fillIn(".code-login-form__email-step input", "updated@example.com");
    await click(".code-login-form__password-toggle");

    assert.dom("#login-form").exists("returns to password login");
    assert
      .dom(".login-title")
      .hasText(i18n("login.header_title"), "restores the welcome heading");
    assert
      .dom("#login-account-name")
      .hasValue("updated@example.com", "preserves the updated email");
    assert.strictEqual(sessionRequests().length, 0, "does not submit a login");
  });

  test("keeps a username on the password form only", async function (assert) {
    await visit("/login");
    await fillIn("#login-account-name", "eviltrout");
    await click("#one-time-code-link");

    assert
      .dom(".code-login-form__email-step input")
      .hasValue("", "leaves the email field blank for a username");

    await click(".code-login-form__password-toggle");

    assert
      .dom("#login-account-name")
      .hasValue("eviltrout", "preserves the username when switching back");
  });

  test("keeps a password challenge bound to the submitted account after visiting code login", async function (assert) {
    await visit("/login");
    await click("#one-time-code-link");
    await visit("/login");
    await fillIn("#login-account-name", "eviltrout");
    await fillIn("#login-account-password", "need-second-factor");
    await click("#login-button");
    assert.dom("#second-factor").isVisible("asks for the second factor");

    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "other@example.com");
    await click(".code-login-form__password-toggle");
    assert.dom("#second-factor").isVisible("resumes the password challenge");
    await fillIn("#login-second-factor", "123456");

    const requests = sessionRequests();
    assert.strictEqual(
      requests.length,
      2,
      "submits the password and the second factor"
    );
    const challenge = parsePostData(requests[1].requestBody);
    assert.strictEqual(
      challenge.login,
      "eviltrout",
      "keeps the original login name"
    );
    assert.strictEqual(
      challenge.second_factor_token,
      "123456",
      "submits the entered token"
    );
  });

  test("resumes a pending code only during the current login visit", async function (assert) {
    let requests = 0;
    pretender.post("/session/login-code", () => {
      requests++;
      return response({ success: "OK" });
    });

    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "person@example.com");
    await click(".code-login-form__continue");
    await visit("/login");
    await visit("/login?mode=code");

    assert
      .dom(".code-login-form__instructions")
      .includesText(
        "person@example.com",
        "resumes the address that received the code"
      );
    assert.strictEqual(requests, 1, "does not request a second code");

    await visit("/latest");
    await visit("/login?mode=code");
    assert
      .dom(".code-login-form__email-step input")
      .hasValue("", "a new visit starts without the previous attempt");
  });

  test("an explicit switch with a different email starts a new code login", async function (assert) {
    const recipients = [];
    pretender.post("/session/login-code", (request) => {
      recipients.push(parsePostData(request.requestBody).email);
      return response({ success: "OK" });
    });

    await visit("/login");
    await fillIn("#login-account-name", "first@example.com");
    await click("#one-time-code-link");
    await click(".code-login-form__continue");

    await visit("/login");
    await fillIn("#login-account-name", "second@example.com");
    await click("#one-time-code-link");
    assert
      .dom(".code-login-form__email-step input")
      .hasValue(
        "second@example.com",
        "offers the new address for confirmation"
      );

    await click(".code-login-form__continue");
    await click(".code-login-form__resend");
    assert.deepEqual(
      recipients,
      ["first@example.com", "second@example.com", "second@example.com"],
      "both the new code and its resend go to the new address"
    );
  });

  test("an explicit switch with the same email keeps the pending code", async function (assert) {
    pretender.post("/session/login-code", () => response({ success: "OK" }));
    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "person@example.com");
    await click(".code-login-form__continue");

    await visit("/login");
    await fillIn("#login-account-name", " Person@example.com ");
    await click("#one-time-code-link");
    assert
      .dom(".code-login-form__instructions")
      .includesText(
        "person@example.com",
        "ignores case and surrounding whitespace"
      );
  });

  test("a new code login can start after an approval confirmation", async function (assert) {
    pretender.post("/session/login-code", () => response({ success: "OK" }));
    pretender.post("/session/login-code/verify", () =>
      response({ pending_approval: true })
    );

    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "person@example.com");
    await click(".code-login-form__continue");
    await fillIn(".d-otp-input", "123456");
    assert
      .dom(".code-login-form__pending-approval-step")
      .exists("shows the approval confirmation");

    await visit("/login");
    await fillIn("#login-account-name", "other@example.com");
    await click("#one-time-code-link");
    assert
      .dom(".code-login-form__email-step input")
      .hasValue("other@example.com", "the explicit link starts a fresh login");
  });

  test("changing the email discards the pending code when switching modes", async function (assert) {
    pretender.post("/session/login-code", () => response({ success: "OK" }));
    await visit("/login?mode=code");
    await fillIn(".code-login-form__email-step input", "person@example.com");
    await click(".code-login-form__continue");
    await click(".code-login-form__change-email");
    await fillIn(".code-login-form__email-step input", "updated@example.com");
    await click(".code-login-form__password-toggle");
    await click("#one-time-code-link");

    assert
      .dom(".code-login-form__email-step input")
      .hasValue(
        "updated@example.com",
        "offers the new address for a fresh request"
      );
  });

  test("only an available explicit code mode opens code login", async function (assert) {
    await visit("/login?mode=code");
    assert.dom(".code-login-form").exists("opens the available code login");

    await visit("/login?mode=unknown");
    assert.dom("#login-form").exists("ignores an unknown login mode");

    this.siteSettings.enable_local_logins_via_code = false;
    await visit("/login?mode=code");
    assert.dom("#login-form").exists("ignores unavailable code login");
    assert
      .dom("#one-time-code-link")
      .doesNotExist("hides the unavailable option");
  });
});
