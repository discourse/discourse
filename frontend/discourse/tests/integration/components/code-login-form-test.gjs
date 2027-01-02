import { tracked } from "@glimmer/tracking";
import {
  clearRender,
  click,
  fillIn,
  find,
  render,
  rerender,
  settled,
  triggerEvent,
  waitFor,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import CodeLoginForm from "discourse/components/code-login-form";
import ModalContainer from "discourse/components/modal-container";
import LoginCodeAttempt from "discourse/lib/login-code-attempt";
import { withPluginApi } from "discourse/lib/plugin-api";
import DiscourseURL from "discourse/lib/url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { i18n } from "discourse-i18n";

function stubCodeRequest() {
  pretender.get("/session/hp.json", () =>
    response({ value: "hp-value", challenge: "abc", expires_in: 300 })
  );
  pretender.post("/session/login-code", () => response({ success: "OK" }));
}

async function goToCodeStep(attempt) {
  await render(
    <template>
      <CodeLoginForm @attempt={{attempt}} /><ModalContainer />
    </template>
  );
  await fillIn(
    ".code-login-form__email-step .form-kit__control-input",
    "user@example.com"
  );
  await formKit().submit();
}

async function selectLocalAvatar() {
  await click(".code-login-form__avatar");
  const file = new File(["avatar"], "avatar.png", { type: "image/png" });
  const transfer = new DataTransfer();
  transfer.items.add(file);
  find("#deferred-avatar-upload").files = transfer.files;
  await triggerEvent("#deferred-avatar-upload", "change");
  await click(".avatar-selector-modal .btn-primary");
  return file;
}

module("Integration | Component | CodeLoginForm", function (hooks) {
  setupRenderingTest(hooks);

  test("renders the email step initially", async function (assert) {
    await render(
      <template><CodeLoginForm @initialEmail="foo@example.com" /></template>
    );

    assert.dom(".code-login-form__email-step").exists();
    assert.form().field("email").hasValue("foo@example.com");
    assert
      .dom(".code-login-form__email-step .form-kit__control-input")
      .hasAttribute("autocomplete", "username");
    assert.dom(".d-otp-input").doesNotExist();
    assert.dom(".code-login-form__hidden-email").doesNotExist();
  });

  test("rejects an invalid email address", async function (assert) {
    await render(<template><CodeLoginForm /></template>);

    await formKit().field("email").fillIn("not-an-email");
    await formKit().submit();

    assert.form().field("email").hasError(i18n("user.email.invalid"));
    assert.dom(".code-login-form__email-step").exists();
  });

  test("advances to the code step after submitting an email", async function (assert) {
    stubCodeRequest();

    await goToCodeStep();

    assert.dom(".code-login-form__code-step").exists();
    assert
      .dom(".code-login-form__instructions")
      .includesText("user@example.com");
    assert.dom(".d-otp-input").exists();
    assert.dom(".code-login-form__resend").exists();
    assert
      .dom(".code-login-form__change-email")
      .exists("the email can still be corrected before verification");
  });

  test("a remounted code form shows the rate limit from the pending verification", async function (assert) {
    const attempt = new LoginCodeAttempt("code");
    const visible = tracked(true);
    const message = "Please wait 42 seconds before trying again.";
    let finishVerification;
    pretender.post("/session/login-code/verify", async () => {
      await new Promise((resolve) => (finishVerification = resolve));
      return response(429, { errors: [message], error_type: "rate_limit" });
    });

    await render(
      <template>
        {{#if visible.value}}
          <CodeLoginForm
            @attempt={{attempt}}
            @initialEmail="user@example.com"
          />
        {{/if}}
      </template>
    );
    const verification = fillIn(".d-otp-input", "123456");
    await waitUntil(() => finishVerification);
    visible.value = false;
    await rerender();
    visible.value = true;
    await rerender();
    finishVerification();
    await verification;

    assert
      .dom(".code-login-form__error")
      .includesText(message, "the wait time survives remounting");
    assert
      .dom(".code-login-form__verify")
      .isEnabled("verification is no longer pending");
  });

  test("signup requests declare their intent and context", async function (assert) {
    let requestParams;
    pretender.get("/session/hp.json", () =>
      response({ value: "hp-value", challenge: "abc", expires_in: 300 })
    );
    pretender.post("/session/login-code", (request) => {
      requestParams = new URLSearchParams(request.requestBody);
      return response({ success: "OK" });
    });

    await render(
      <template>
        <CodeLoginForm @context="signup" @signupContext="opaque-context" />
      </template>
    );
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();

    assert.strictEqual(
      requestParams.get("signup"),
      "true",
      "the request identifies signup intent"
    );
    assert.strictEqual(
      requestParams.get("signup_context"),
      "opaque-context",
      "the request forwards the opaque signup context"
    );
    assert
      .dom(".code-login-form__code-step")
      .exists("the form advances after the request succeeds");
  });

  test("email invitations request a code without exposing the address", async function (assert) {
    let requestParams;
    pretender.get("/session/hp.json", () =>
      response({ value: "hp-value", challenge: "abc", expires_in: 300 })
    );
    pretender.post("/session/login-code", (request) => {
      requestParams = new URLSearchParams(request.requestBody);
      return response({ success: "OK" });
    });

    await render(
      <template>
        <CodeLoginForm
          @context="invite"
          @emailLocked={{true}}
          @initialEmail="u***@example.com"
          @inviteKey="invite-key"
        />
      </template>
    );

    assert
      .dom(".code-login-form__email-step input")
      .doesNotExist("the masked address is not rendered in an editable field");

    await click(".code-login-form__continue");

    assert.strictEqual(
      requestParams.get("invite_key"),
      "invite-key",
      "the code request identifies the invitation"
    );
    assert
      .dom(".code-login-form__code-step")
      .exists("the code entry step is shown");
    assert
      .dom(".code-login-form__change-email")
      .doesNotExist("the scoped invitation address cannot be changed");
  });

  test("runs create-account behavior transformers only when submitting the chosen username", async function (assert) {
    stubCodeRequest();

    let transformed = false;
    let verificationRequests = 0;
    withPluginApi((api) =>
      api.registerBehaviorTransformer("create-account", async ({ next }) => {
        transformed = true;
        return next();
      })
    );
    pretender.post("/session/login-code/verify", (request) => {
      verificationRequests++;
      const params = new URLSearchParams(request.requestBody);
      return response(
        params.get("username")
          ? { success: false, message: "Signup verification failed" }
          : {
              username_required: true,
              username: "jane",
              avatar_template: "/letter/j.png",
            }
      );
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");

    assert.false(
      transformed,
      "checking the email code does not run account creation challenges"
    );
    await click(".code-login-form__continue-to-site");

    assert.true(transformed, "account creation passes through the transformer");
    assert.strictEqual(
      verificationRequests,
      2,
      "the transformer continues to account creation"
    );
    assert
      .dom(".code-login-form__signup-details-step")
      .exists("signup remains on the username step after rejection");
    assert
      .dom(".code-login-form__signup-details-step > p.code-login-form__error")
      .hasText(
        "Signup verification failed",
        "the account creation rejection is shown"
      );
  });

  test("automatically creates an account with a server-generated username", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    let transformed = false;
    const verificationParams = [];
    withPluginApi((api) =>
      api.registerBehaviorTransformer("create-account", async ({ next }) => {
        transformed = true;
        return next();
      })
    );
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      verificationParams.push(params);
      return response(
        params.get("username")
          ? { account_created: true, redirect_url: "/welcome" }
          : {
              username_required: true,
              generated_username: true,
              username: "generated-name",
            }
      );
    });

    await render(
      <template>
        <CodeLoginForm @context="signup" @signupContext="opaque-context" />
      </template>
    );
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");
    await waitUntil(() => redirect.calledOnce);
    await settled();

    assert.true(transformed, "the actual creation runs account security gates");
    assert.strictEqual(
      verificationParams.length,
      2,
      "creation is submitted once"
    );
    assert.strictEqual(
      verificationParams[1].get("username"),
      "generated-name",
      "the generated username is submitted through the normal endpoint"
    );
    assert.deepEqual(
      verificationParams.map((params) => params.get("signup_context")),
      ["opaque-context", "opaque-context"],
      "the context accompanies verification and account creation"
    );
    assert
      .dom(".code-login-form__new-account")
      .doesNotExist("generated mode does not ask for identity details");
  });

  test("reveals a stable manual fallback after two generated retries", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    const submittedUsernames = [];
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      submittedUsernames.push(params.get("username"));
      return response({
        username_required: true,
        generated_username: true,
        username: `generated-${submittedUsernames.length}`,
      });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");
    await waitFor(".code-login-form__new-account");
    await settled();

    assert.deepEqual(
      submittedUsernames,
      [null, "generated-1", "generated-2"],
      "the flow makes the initial verification and exactly two automatic retries"
    );
    assert
      .dom("#code-login-username")
      .hasValue("generated-3", "the final candidate remains editable");
    assert.false(redirect.called, "the rejected attempts do not redirect");
  });

  test("does not mutate or redirect after an automatic verification is destroyed", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    let resolveCreation;
    let creationStarted = false;
    withPluginApi((api) =>
      api.registerBehaviorTransformer("create-account", async ({ next }) => {
        creationStarted = true;
        await new Promise((resolve) => (resolveCreation = resolve));
        return next();
      })
    );
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      return response(
        params.get("username")
          ? { account_created: true, redirect_url: "/welcome" }
          : {
              username_required: true,
              generated_username: true,
              username: "generated-name",
            }
      );
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    const verification = fillIn(".d-otp-input", "123456");
    await waitUntil(() => creationStarted);

    const teardown = clearRender();
    resolveCreation();
    await Promise.all([verification, teardown]);
    await settled();

    assert.false(redirect.called, "the destroyed flow does not redirect");
    assert.dom(".code-login-form").doesNotExist("the form stays destroyed");
  });

  test("ignores an in-flight username response after destruction", async function (assert) {
    stubCodeRequest();
    let resolveUsername;
    let usernameRequestStarted = false;
    pretender.post("/session/login-code/verify", () =>
      response({ username_required: true, username: "generated-name" })
    );
    pretender.get("/u/check_username", async () => {
      usernameRequestStarted = true;
      await new Promise((resolve) => (resolveUsername = resolve));
      return response({ available: true, avatar_template: "/letter/g.png" });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    const verification = fillIn(".d-otp-input", "123456");
    await waitUntil(() => usernameRequestStarted);

    const teardown = clearRender();
    resolveUsername();
    await Promise.all([verification, teardown]);
    await settled();

    assert.dom(".code-login-form").doesNotExist("the form stays destroyed");
  });

  test("waits for interaction when automatic generated account creation is disabled", async function (assert) {
    stubCodeRequest();
    let transformed = false;
    let verificationRequests = 0;
    withPluginApi((api) => {
      api.registerValueTransformer(
        "code-login-auto-create-account",
        () => false
      );
      api.registerBehaviorTransformer("create-account", async ({ next }) => {
        transformed = true;
        return next();
      });
    });
    pretender.post("/session/login-code/verify", (request) => {
      verificationRequests++;
      const params = new URLSearchParams(request.requestBody);
      return response(
        params.get("username")
          ? { success: false, message: "Interaction is required" }
          : {
              username_required: true,
              generated_username: true,
              username: "generated-name",
            }
      );
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");

    assert.strictEqual(
      verificationRequests,
      1,
      "creation does not run automatically"
    );
    assert.false(
      transformed,
      "the account security gate has not run prematurely"
    );
    assert
      .dom(".code-login-form__signup-details-step")
      .exists("the interaction step is visible");
    assert
      .dom(".login-title")
      .hasText(
        i18n("code_login.account_details_title"),
        "generated mode uses the generic account details heading"
      );
    assert
      .dom(".code-login-form__continue-to-site")
      .exists("the normal final action remains available");

    await click(".code-login-form__continue-to-site");

    assert.true(transformed, "the security gate runs after interaction");
    assert.strictEqual(
      verificationRequests,
      2,
      "creation uses the normal request"
    );
  });

  test("shows a request error without advancing to the code step", async function (assert) {
    const error =
      "New registrations are not allowed from your IP address (maximum limit reached). Contact a staff member.";
    pretender.get("/session/hp.json", () =>
      response({ value: "hp-value", challenge: "abc", expires_in: 300 })
    );
    let resolveRequest;
    pretender.post("/session/login-code", async () => {
      await new Promise((resolve) => (resolveRequest = resolve));
      return response({ error });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    formKit().submit();
    await waitUntil(() => resolveRequest);

    assert
      .dom(".code-login-form__continue")
      .isDisabled("continue is disabled while the code is being sent");

    resolveRequest();
    await settled();

    assert
      .dom(".code-login-form__email-step")
      .exists("the email step remains visible");
    assert
      .dom(".code-login-form__error")
      .hasText(error, "the account limit error is shown inline");
    assert
      .dom(".code-login-form__code-step")
      .doesNotExist("the code step is not rendered");
    assert.dom(".d-otp-input").doesNotExist("the code input is not rendered");
  });

  test("keeps a hidden email field for password managers after the email step", async function (assert) {
    stubCodeRequest();

    await goToCodeStep();

    assert
      .dom(".code-login-form__hidden-email")
      .hasValue("user@example.com")
      .hasAttribute("autocomplete", "username")
      .hasAttribute("readonly");

    await click(".code-login-form__change-email");

    assert.dom(".code-login-form__hidden-email").doesNotExist();
  });

  test("explains password removal and waits for confirmation before continuing", async function (assert) {
    stubCodeRequest();
    const requests = [];
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      requests.push(params);
      return response(
        params.get("confirm_password_removal") === "true"
          ? { success: "OK", redirect_url: "/latest" }
          : { password_removal_required: true }
      );
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(".code-login-form__password-removal")
      .hasText(i18n("email_login.password_removal_explanation"));
    assert.strictEqual(requests.length, 1);
    assert.false(requests[0].has("confirm_password_removal"));
    assert.false(redirect.called);

    await click(".code-login-form__confirm-password-removal");

    assert.strictEqual(requests.length, 2);
    assert.strictEqual(requests[1].get("confirm_password_removal"), "true");
    assert.true(redirect.calledWith("/latest"));
  });

  test("shows a read-only error when continuing after the explanation", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      return params.get("confirm_password_removal") === "true"
        ? response(503, { error_type: "read_only" })
        : response({ password_removal_required: true });
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");
    await click(".code-login-form__confirm-password-removal");

    assert
      .dom(".code-login-form__error")
      .hasText(this.owner.lookup("service:login").readOnlyLoginMessage);
    assert.dom(".code-login-form__confirm-password-removal").isNotDisabled();
  });

  test("changing email discards password removal confirmation", async function (assert) {
    stubCodeRequest();
    const requests = [];
    pretender.post("/session/login-code/verify", (request) => {
      requests.push(new URLSearchParams(request.requestBody));
      return response({ password_removal_required: true });
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");
    await click(".code-login-form__confirm-password-removal");
    await click(".code-login-form__change-email");
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "other@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "654321");

    assert.strictEqual(requests.length, 3);
    assert.false(requests[2].has("confirm_password_removal"));
    assert.dom(".code-login-form__password-removal").exists();
  });

  test("shows an error and clears the input for a wrong code", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({ error: i18n("email_login_code.invalid_code") })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "000000");

    assert
      .dom(".code-login-form__error")
      .hasText(i18n("email_login_code.invalid_code"));
    assert.dom(".d-otp-input").hasValue("", "the code input is cleared");
  });

  test("collects valid account details before submitting for approval", async function (assert) {
    stubCodeRequest();
    this.siteSettings.enable_random_usernames = true;
    this.site.setProperties({
      full_name_required_for_signup: true,
      full_name_visible_in_signup: true,
    });

    const verifyRequests = [];
    let accountDetailAttempts = 0;
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      verifyRequests.push(params);

      if (!params.get("signup_token")) {
        return response({
          signup_details_required: true,
          signup_token: "signup-token",
          username: "suggested-name",
          expires_in: 600,
        });
      }

      accountDetailAttempts++;
      return accountDetailAttempts === 1
        ? response({
            error: "Password is too common",
            password_error: "Choose a more secure password",
          })
        : response({ pending_approval: true });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(".login-title")
      .hasText(i18n("code_login.account_details_title"));
    assert.dom(".code-login-form__account-details-step").exists();
    assert
      .dom(".code-login-form__create-password")
      .hasClass("btn-link", "the optional password action uses link styling")
      .hasText(i18n("code_login.create_password_optional"));
    assert.dom("#new-account-password").doesNotExist();
    assert
      .dom(".code-login-form__change-email")
      .doesNotExist("a verified email cannot be changed from account details");

    await click(".code-login-form__create-password");
    assert.dom("#new-account-password").hasAttribute("type", "password");
    assert.strictEqual(
      document.querySelector("#new-account-password").getBoundingClientRect()
        .width,
      document.querySelector("#code-login-username").getBoundingClientRect()
        .width,
      "the password and username inputs have the same visible width"
    );
    await click(".toggle-password-mask");
    assert
      .dom("#new-account-password")
      .hasAttribute("type", "text", "the standard mask control reveals it");
    await fillIn("#new-account-password", "short");
    assert
      .dom(".code-login-form__submit-approval")
      .isDisabled("a locally invalid password cannot be submitted");
    await fillIn("#new-account-password", "Correct Horse Battery Staple");

    assert.strictEqual(
      verifyRequests.length,
      1,
      "verifying the code does not create the account"
    );

    await fillIn("#code-login-username", "taken");
    await waitFor(".code-login-form__submit-approval[disabled]");
    assert
      .dom(".code-login-form__username-field .code-login-form__error")
      .includesText("nottaken");

    await fillIn("#code-login-username", "chosen-name");
    await waitFor(".code-login-form__submit-approval:not([disabled])");
    await click(".code-login-form__submit-approval");

    assert
      .dom(".code-login-form__name-field .code-login-form__error")
      .hasText(i18n("user.name.required"));
    assert.strictEqual(
      verifyRequests.length,
      1,
      "invalid details are not submitted"
    );

    await fillIn("#code-login-name", "  Chosen Name  ");
    await click(".code-login-form__submit-approval");

    assert
      .dom(".code-login-form__account-details-step")
      .exists("a server error keeps the details editable");
    assert.dom("#code-login-username").hasValue("chosen-name");
    assert.dom("#code-login-name").hasValue("  Chosen Name  ");
    assert
      .dom("#new-account-password")
      .hasValue("Correct Horse Battery Staple");
    assert
      .dom("#password-validation")
      .includesText("Choose a more secure password");
    assert.strictEqual(accountDetailAttempts, 1, "the first attempt failed");

    await fillIn("#new-account-password", "A different secure password 42!");
    await click(".code-login-form__submit-approval");

    assert.dom(".code-login-form__pending-approval-step").exists();
    assert.strictEqual(verifyRequests[1].get("signup_token"), "signup-token");
    assert.strictEqual(verifyRequests[1].get("username"), "chosen-name");
    assert.strictEqual(verifyRequests[1].get("name"), "Chosen Name");
    assert.strictEqual(
      verifyRequests[2].get("password"),
      "A different secure password 42!",
      "the password is only sent with final account-detail submissions"
    );
    assert.strictEqual(
      accountDetailAttempts,
      2,
      "the verified continuation can be retried"
    );
  });

  test("restores a verified signup continuation at the account details step", async function (assert) {
    this.owner.lookup("service:session-store").setObject({
      key: "email-code-signup-continuation",
      value: {
        email: "user@example.com",
        expiresAt: Date.now() + 60_000,
        signupToken: "signup-token",
        username: "",
      },
    });

    let verificationRequests = 0;
    pretender.post("/session/login-code/verify", () => {
      verificationRequests++;
      return response({ pending_approval: true });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);

    assert
      .dom(".code-login-form__account-details-step")
      .exists("the account details step is restored");
    assert
      .dom(".code-login-form__hidden-email")
      .hasValue("user@example.com", "the verified email is preserved");
    assert.strictEqual(
      verificationRequests,
      0,
      "restoring the continuation does not create an account"
    );

    await fillIn("#code-login-username", "chosen-name");
    await waitFor(".code-login-form__submit-approval:not([disabled])");
    await click(".code-login-form__submit-approval");

    assert.strictEqual(verificationRequests, 1, "the proof remains usable");
    assert
      .dom(".code-login-form__pending-approval-step")
      .exists("valid details submit for approval");
  });

  test("preserves approval signup details when an account creation transformer rejects submission", async function (assert) {
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    this.owner.lookup("service:session-store").setObject({
      key: "email-code-signup-continuation",
      value: {
        email: "user@example.com",
        expiresAt: Date.now() + 60_000,
        signupToken: "signup-token",
        username: "",
      },
    });

    let rejected = true;
    withPluginApi((api) => {
      api.registerBehaviorTransformer("create-account", async ({ next }) =>
        rejected ? { success: false, message: "Complete the CAPTCHA" } : next()
      );
    });
    let verificationRequests = 0;
    pretender.post("/session/login-code/verify", () => {
      verificationRequests++;
      return response({ pending_approval: true });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn("#code-login-username", "chosen-name");
    await waitFor(".code-login-form__submit-approval:not([disabled])");
    await click(".code-login-form__submit-approval");

    assert.false(redirect.called, "a rejected submission does not redirect");
    assert.strictEqual(
      verificationRequests,
      0,
      "rejection prevents account creation"
    );
    assert
      .dom("#code-login-username")
      .hasValue("chosen-name", "the username is preserved");
    assert
      .dom(".code-login-form__account-details-step")
      .includesText(
        "Complete the CAPTCHA",
        "the rejection is shown for correction"
      );
    assert
      .dom(".code-login-form__submit-approval")
      .isNotDisabled("submission can be retried");

    rejected = false;
    await click(".code-login-form__submit-approval");

    assert.strictEqual(
      verificationRequests,
      1,
      "corrected details are submitted once"
    );
    assert
      .dom(".code-login-form__pending-approval-step")
      .exists("the retry reaches pending approval");
  });

  test("ignores missing and expired signup continuations", async function (assert) {
    const sessionStore = this.owner.lookup("service:session-store");

    await render(<template><CodeLoginForm @context="signup" /></template>);

    assert
      .dom(".code-login-form__email-step")
      .exists("a missing continuation starts a fresh signup");

    sessionStore.setObject({
      key: "email-code-signup-continuation",
      value: {
        email: "user@example.com",
        expiresAt: Date.now() - 1,
        signupToken: "expired-token",
        username: "",
      },
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);

    assert
      .dom(".code-login-form__email-step")
      .exists("an expired continuation starts a fresh signup");
    assert.strictEqual(
      sessionStore.getObject("email-code-signup-continuation"),
      null,
      "the expired continuation is removed"
    );
  });

  test("shows the pending approval screen after a valid signup code", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({ pending_approval: true })
    );

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(".login-title")
      .hasText(i18n("code_login.pending_approval_title"));
    assert
      .dom(".login-subheader")
      .hasText(i18n("code_login.pending_approval_instructions"));
    assert
      .dom(".code-login-form__pending-approval-step")
      .hasNoText("does not add extra instructions below the explanation");
    assert.dom(".d-otp-input").doesNotExist("removes the code input");
    assert.dom(".code-login-form__resend").doesNotExist("removes resend");
  });

  test("keeps password removal confirmation while retrying a second factor", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      if (params.get("confirm_password_removal") !== "true") {
        return response({ password_removal_required: true });
      }
      const factor = params.get("second_factor_token");
      if (!factor) {
        return response({ second_factor_required: true, totp_enabled: true });
      }
      return response(
        factor === "654321"
          ? { success: "OK", redirect_url: "/latest" }
          : { error: "Incorrect authentication code" }
      );
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");
    await click(".code-login-form__confirm-password-removal");
    await fillIn(".code-login-form__second-factor-step .d-otp-input", "000000");
    await click(".code-login-form__verify");
    assert
      .dom(".code-login-form__error")
      .hasText("Incorrect authentication code");

    await fillIn(".code-login-form__second-factor-step .d-otp-input", "654321");
    await click(".code-login-form__verify");

    assert.dom(".code-login-form__password-removal").doesNotExist();
    assert.true(redirect.calledWith("/latest"));
  });

  test("shows the second factor form when required", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        second_factor_required: true,
        totp_enabled: true,
        backup_codes_enabled: true,
      })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.dom("#second-factor h3").hasText(i18n("login.second_factor_title"));

    await fillIn(".second-factor-token-input", "123");
    await click(".toggle-second-factor-method");

    assert
      .dom("#second-factor h3")
      .hasText(i18n("login.second_factor_backup_title"));
    assert
      .dom(".second-factor-token-input")
      .hasValue("", "does not carry the typed code over");
  });

  test("sends prefilled user fields with the code, skipping the extra step", async function (assert) {
    stubCodeRequest();
    this.owner
      .lookup("service:site")
      .set("user_fields", [
        { id: 7, position: 1, required: true, show_on_signup: true },
      ]);
    withPluginApi((api) =>
      api.registerValueTransformer("code-login-user-field-values", () => ({
        7: "true",
      }))
    );

    let verifyParams;
    pretender.post("/session/login-code/verify", (request) => {
      verifyParams = new URLSearchParams(request.requestBody);

      return response({
        username_required: true,
        username: "jane",
        avatar_template: "/letter/j.png",
        can_upload_avatar: true,
      });
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.strictEqual(
      verifyParams.get("user_fields[7]"),
      "true",
      "the prefilled answer rides along with the code"
    );
    assert
      .dom(".code-login-form__user-fields-step")
      .doesNotExist("the fields are already answered, so the step is skipped");

    await click(".code-login-form__continue-to-site");

    assert.strictEqual(
      verifyParams.get("username"),
      "jane",
      "the final request submits the chosen username"
    );
    assert.strictEqual(
      verifyParams.get("user_fields[7]"),
      "true",
      "the prefilled answer is retained for account creation"
    );
  });

  test("withholds prefilled user fields while a required one is unanswered", async function (assert) {
    stubCodeRequest();
    this.owner.lookup("service:site").set("user_fields", [
      { id: 7, position: 1, required: true, show_on_signup: true },
      { id: 8, position: 2, required: true, show_on_signup: true },
    ]);
    withPluginApi((api) =>
      api.registerValueTransformer("code-login-user-field-values", () => ({
        7: "true",
      }))
    );

    let verifyParams;
    pretender.post("/session/login-code/verify", (request) => {
      verifyParams = new URLSearchParams(request.requestBody);

      return response({ user_fields_required: true });
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.strictEqual(
      verifyParams.get("user_fields[7]"),
      null,
      "a partial set is not sent, which the server would read as complete"
    );
    assert
      .dom(".code-login-form__user-fields-step")
      .exists("the remaining field is still collected");
  });

  test("collects a required full name before completing signup", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");

    const verifyRequests = [];
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      verifyRequests.push(params);

      if (params.get("username")) {
        return response({
          account_created: true,
          user: {
            id: 1,
            username: "jane",
            avatar_template: "/letter/j.png",
          },
          redirect_url: "/latest",
        });
      }

      if (params.get("name")) {
        return response({
          username_required: true,
          username: "jane",
          avatar_template: "/letter/j.png",
          can_upload_avatar: true,
        });
      }

      return response({ name_required: true });
    });

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.dom(".code-login-form__user-fields-step").exists();
    assert
      .dom("#code-login-name")
      .exists()
      .hasAttribute("autocomplete", "name");

    await click(".code-login-form__verify");

    assert
      .dom(".code-login-form__name-field .code-login-form__error")
      .hasText(i18n("user.name.required"));
    assert.strictEqual(
      verifyRequests.length,
      1,
      "an empty name is not submitted"
    );

    await fillIn("#code-login-name", "  Jane Doe  ");
    await click(".code-login-form__verify");

    assert.strictEqual(verifyRequests.length, 2);
    assert.strictEqual(
      verifyRequests[1].get("name"),
      "Jane Doe",
      "the trimmed name is sent"
    );
    assert.dom(".code-login-form__signup-details-step").exists();
    assert
      .dom("#code-login-username")
      .hasValue("jane", "the suggested username is prefilled");
    await click(".code-login-form__continue-to-site");

    assert.strictEqual(
      verifyRequests.length,
      3,
      "Continue submits account creation"
    );
    assert.strictEqual(
      verifyRequests[2].get("name"),
      "Jane Doe",
      "the full name is retained for account creation"
    );
    assert.strictEqual(
      verifyRequests[2].get("username"),
      "jane",
      "the chosen username is submitted"
    );
    assert.true(
      redirect.calledOnceWithExactly("/latest"),
      "signup completes after username selection"
    );
  });

  test("regenerates a random username suggestion before creating the account", async function (assert) {
    this.siteSettings.enable_random_usernames = true;
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: "jane",
        avatar_template: "/letter/j.png",
        can_upload_avatar: true,
      })
    );
    pretender.get("/u/random-username.json", () =>
      response({
        username: "QuietFalcon",
        avatar_template: "/letter/q.png",
      })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.dom("#code-login-username").hasValue("jane");
    assert.dom(".code-login-form__avatar img").hasAttribute("src", /letter\/j/);

    await click(".code-login-form__username-regen");

    assert.dom("#code-login-username").hasValue("QuietFalcon");
    assert
      .dom(".code-login-form__avatar img")
      .hasAttribute("src", /letter\/q/, "the avatar follows the new username");
    assert.dom(".code-login-form__continue-to-site").isEnabled();
  });

  test("keeps continue disabled when the regenerated username is unavailable", async function (assert) {
    this.siteSettings.enable_random_usernames = true;
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: "jane",
        avatar_template: "/letter/j.png",
        can_upload_avatar: true,
      })
    );
    // The default pretender handler reports the username "taken" as
    // unavailable with the suggestion "nottaken".
    pretender.get("/u/random-username.json", () =>
      response({ username: "taken", avatar_template: "/letter/t.png" })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    await click(".code-login-form__username-regen");

    assert.dom("#code-login-username").hasValue("taken");
    assert
      .dom(".code-login-form__username-field .code-login-form__error")
      .hasText(
        i18n("code_login.username_unavailable", { suggestion: "nottaken" })
      );
    assert.dom(".code-login-form__continue-to-site").isDisabled();
  });

  test("previews the avatar for a valid username and uses a person icon otherwise", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: null,
        avatar_template: null,
        can_upload_avatar: true,
      })
    );
    pretender.get("/u/check_username", (request) =>
      response(
        request.queryParams.username === "taken"
          ? { available: false }
          : { available: true, avatar_template: "/letter/j.png" }
      )
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(".code-login-form__avatar .d-icon-user")
      .exists("a blank username has a neutral person icon");
    assert
      .dom(".code-login-form__avatar img")
      .doesNotExist("the fallback avatar is hidden");

    await fillIn("#code-login-username", "jane");

    assert
      .dom(".code-login-form__avatar img")
      .hasAttribute(
        "src",
        /letter\/j/,
        "the preview matches the validated username"
      );
    assert
      .dom(".code-login-form__avatar .d-icon-user")
      .doesNotExist("the letter avatar replaces the icon");

    await fillIn("#code-login-username", "taken");

    assert
      .dom(".code-login-form__avatar .d-icon-user")
      .exists("an unavailable username has no letter preview");

    await fillIn("#code-login-username", "jane");
    await fillIn("#code-login-username", "");

    assert
      .dom(".code-login-form__avatar .d-icon-user")
      .exists("clearing the username restores the icon");
    assert
      .dom(".code-login-form__continue-to-site")
      .isDisabled("a username is still required");
  });

  test("hides the regenerate button and makes the user pick by default", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: null,
        avatar_template: null,
        can_upload_avatar: true,
      })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.dom(".code-login-form__username-regen").doesNotExist();
    assert
      .dom("#code-login-username")
      .hasNoValue("the generic fallback name isn't prefilled");
    assert.dom(".code-login-form__continue-to-site").isDisabled();
  });

  test("shows username instructions when picking a username", async function (assert) {
    this.siteSettings.show_signup_form_username_instructions = true;
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: null,
        avatar_template: null,
        can_upload_avatar: true,
      })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(
        ".code-login-form__signup-details-step #code-login-username-instructions"
      )
      .hasText(i18n("user.username.instructions"));
  });

  test("shows field instructions on the account details step", async function (assert) {
    this.siteSettings.show_signup_form_username_instructions = true;
    this.siteSettings.show_signup_form_full_name_instructions = true;
    this.site.full_name_visible_in_signup = true;
    this.site.full_name_required_for_signup = true;
    this.owner.lookup("service:session-store").setObject({
      key: "email-code-signup-continuation",
      value: {
        email: "user@example.com",
        expiresAt: Date.now() + 60_000,
        signupToken: "signup-token",
        username: "",
      },
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);

    assert
      .dom(
        ".code-login-form__account-details-step #code-login-username-instructions"
      )
      .hasText(i18n("user.username.instructions"));
    assert
      .dom(
        ".code-login-form__account-details-step #code-login-name-instructions"
      )
      .hasText(i18n("user.name.instructions_required"));
  });

  test("keeps the avatar read-only when it can't be edited", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        username: "jane",
        avatar_template: "/letter/j.png",
        can_upload_avatar: true,
        can_edit_avatar: false,
      })
    );
    pretender.get("/u/check_username", () =>
      response({ available: true, avatar_template: "/letter/j.png" })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert
      .dom(".code-login-form__avatar")
      .isDisabled("prevents opening the picker");
    assert
      .dom(".code-login-form__avatar-edit")
      .doesNotExist("hides the edit icon");
    assert
      .dom(".code-login-form__avatar img")
      .exists("keeps the picture visible");
  });

  test("keeps a local avatar preview without uploading before account creation", async function (assert) {
    stubCodeRequest();
    this.siteSettings.selectable_avatars_mode = "tl2";
    let uploads = 0;
    pretender.post("/uploads.json", () => {
      uploads++;
      return response({ id: 42 });
    });
    pretender.post("/session/login-code/verify", () =>
      response({
        username_required: true,
        can_upload_avatar: true,
        trust_level: 2,
      })
    );
    pretender.get("/u/check_username", () =>
      response({ available: true, avatar_template: "/letter/j.png" })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");
    await selectLocalAvatar();

    const preview = find(".code-login-form__avatar img").getAttribute("src");
    assert.true(preview.startsWith("blob:"), "the preview uses a local file");

    await fillIn("#code-login-username", "jane");
    await fillIn("#code-login-username", "");

    assert
      .dom(".code-login-form__avatar img")
      .hasAttribute(
        "src",
        preview,
        "username changes preserve the selected image"
      );
    assert.strictEqual(
      uploads,
      0,
      "no avatar is uploaded before signup completes"
    );
    assert
      .dom(".code-login-form__continue-to-site")
      .isDisabled("an avatar does not replace the username requirement");
  });

  test("does not redirect when destroyed during the pending avatar upload", async function (assert) {
    stubCodeRequest();
    const redirect = sinon.stub(DiscourseURL, "redirectTo");
    let resolveUpload;
    let uploadStarted = false;
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      return response(
        params.get("username")
          ? {
              account_created: true,
              user: {
                id: 1,
                username: "jane",
                avatar_template: "/letter/j.png",
              },
              can_upload_avatar: true,
              redirect_url: "/latest",
            }
          : { username_required: true, can_upload_avatar: true }
      );
    });
    pretender.get("/u/check_username", () =>
      response({ available: true, avatar_template: "/letter/j.png" })
    );
    pretender.post("/uploads.json", async () => {
      uploadStarted = true;
      await new Promise((resolve) => (resolveUpload = resolve));
      return response({ id: 42 });
    });
    pretender.put("/u/jane/preferences/avatar/pick", () =>
      response({ success: "OK" })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");
    await selectLocalAvatar();
    await fillIn("#code-login-username", "jane");
    const submission = click(".code-login-form__continue-to-site");
    await waitUntil(() => uploadStarted);

    const teardown = clearRender();
    resolveUpload();
    await Promise.all([submission, teardown]);
    await settled();

    assert.false(redirect.called, "the destroyed flow does not redirect");
    assert.dom(".code-login-form").doesNotExist("the form stays destroyed");
  });

  for (const failure of [null, "upload", "pick"]) {
    test(`creates the account before uploading and continues ${failure ? `after ${failure} failure` : "after selecting the avatar"}`, async function (assert) {
      stubCodeRequest();
      const requests = [];
      const redirect = sinon.stub(DiscourseURL, "redirectTo").callsFake(() => {
        requests.push("redirect");
      });
      const alert = sinon.spy(this.owner.lookup("service:dialog"), "alert");
      let uploadBody;
      let creationParams;
      pretender.post("/session/login-code/verify", (request) => {
        const params = new URLSearchParams(request.requestBody);
        let result = { username_required: true, can_upload_avatar: true };
        if (params.get("username")) {
          requests.push("create");
          creationParams = params;
          result = {
            account_created: true,
            user: {
              id: 1,
              username: "jane",
              avatar_template: "/letter/j.png",
            },
            can_upload_avatar: true,
            redirect_url: "/latest",
          };
        }
        return response(result);
      });
      pretender.get("/u/check_username", () =>
        response({ available: true, avatar_template: "/letter/j.png" })
      );
      pretender.post("/uploads.json", (request) => {
        requests.push("upload");
        uploadBody = request.requestBody;
        return failure === "upload"
          ? response(500, { errors: ["Upload failed"] })
          : response({ id: 42 });
      });
      pretender.put("/u/jane/preferences/avatar/pick", (request) => {
        requests.push("pick");
        const params = new URLSearchParams(request.requestBody);
        assert.strictEqual(
          params.get("upload_id"),
          "42",
          "the uploaded image is selected"
        );
        return failure === "pick"
          ? response(500, { errors: ["Selection failed"] })
          : response({ success: "OK" });
      });

      await goToCodeStep(new LoginCodeAttempt());
      await fillIn(".d-otp-input", "123456");
      const file = await selectLocalAvatar();
      await fillIn("#code-login-username", "jane");
      await click(".code-login-form__continue-to-site");

      assert.strictEqual(
        creationParams.get("username"),
        "jane",
        "account creation receives the chosen username"
      );
      assert.strictEqual(
        creationParams.get("login_code"),
        "123456",
        "the verified code accompanies account creation"
      );
      assert.deepEqual(
        requests,
        failure === "upload"
          ? ["create", "upload", "redirect"]
          : ["create", "upload", "pick", "redirect"],
        "signup finishes after attempting the authenticated avatar upload"
      );
      assert.strictEqual(
        uploadBody.get("type"),
        "avatar",
        "the file is uploaded as an avatar"
      );
      assert.strictEqual(
        uploadBody.get("user_id"),
        "1",
        "the upload belongs to the newly created user"
      );
      assert.strictEqual(
        uploadBody.get("files[]").name,
        file.name,
        "the selected file is uploaded"
      );
      assert.true(
        redirect.calledOnceWithExactly("/latest"),
        "signup continues to the destination"
      );
      assert.false(alert.called, "avatar failures do not show a retry dialog");
    });
  }

  test("returns to the email step when using a different email", async function (assert) {
    stubCodeRequest();

    await goToCodeStep();
    await click(".code-login-form__change-email");

    assert.dom(".code-login-form__email-step").exists();
    assert.form().field("email").hasValue("user@example.com");
  });

  test("signup context shows a single step-aware heading that is replaced, not stacked", async function (assert) {
    stubCodeRequest();

    await render(<template><CodeLoginForm @context="signup" /></template>);

    assert.dom(".login-welcome-header").exists({ count: 1 });
    assert.dom(".login-title").hasText(i18n("code_login.signup_title"));
    assert.dom(".login-subheader").doesNotExist();
    assert.dom(".code-login-form__title").doesNotExist();
    assert
      .dom(".code-login-form__instructions")
      .hasText(i18n("code_login.signup_email_instructions"));

    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();

    assert.dom(".code-login-form__code-step").exists();
    assert.dom(".login-welcome-header").exists({ count: 1 });
    assert.dom(".login-title").hasText(i18n("code_login.check_your_email"));
    assert.dom(".login-subheader").includesText("user@example.com");
    assert.dom(".code-login-form__title").doesNotExist();
  });

  test("login context keeps the inline step heading and adds no page header", async function (assert) {
    stubCodeRequest();

    await goToCodeStep();

    assert.dom(".login-welcome-header").doesNotExist();
    assert
      .dom(".code-login-form__title")
      .hasText(i18n("code_login.check_your_email"));
  });
});
