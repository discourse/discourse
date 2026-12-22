import { click, fillIn, render } from "@ember/test-helpers";
import { module, test } from "qunit";
import CodeLoginForm from "discourse/components/code-login-form";
import { withPluginApi } from "discourse/lib/plugin-api";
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

async function goToCodeStep() {
  await render(<template><CodeLoginForm /></template>);
  await fillIn(
    ".code-login-form__email-step .form-kit__control-input",
    "user@example.com"
  );
  await formKit().submit();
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
  });

  test("runs create-account behavior transformers before verifying a signup code", async function (assert) {
    stubCodeRequest();

    let transformed = false;
    let verificationRequests = 0;
    withPluginApi((api) =>
      api.registerBehaviorTransformer("create-account", async ({ next }) => {
        transformed = true;
        return next();
      })
    );
    pretender.post("/session/login-code/verify", () => {
      verificationRequests++;
      return response({ error: i18n("email_login_code.invalid_code") });
    });

    await render(<template><CodeLoginForm @context="signup" /></template>);
    await fillIn(
      ".code-login-form__email-step .form-kit__control-input",
      "user@example.com"
    );
    await formKit().submit();
    await fillIn(".d-otp-input", "000000");

    assert.true(
      transformed,
      "the signup verification passes through the transformer"
    );
    assert.strictEqual(
      verificationRequests,
      1,
      "the transformer continues to code verification"
    );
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
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      requests.push(params);
      return response(
        params.get("confirm_password_removal") === "true"
          ? { error: i18n("email_login_code.invalid_code") }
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

    await click(".code-login-form__confirm-password-removal");

    assert.strictEqual(requests.length, 2);
    assert.strictEqual(requests[1].get("confirm_password_removal"), "true");
    assert
      .dom(".code-login-form__error")
      .hasText(i18n("email_login_code.invalid_code"));
    assert.dom(".d-otp-input").hasValue("");

    await fillIn(".d-otp-input", "654321");
    assert.false(requests[2].has("confirm_password_removal"));
    assert.dom(".code-login-form__password-removal").exists();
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

  test("keeps password removal confirmation while retrying a second factor", async function (assert) {
    stubCodeRequest();
    const requests = [];
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      requests.push(params);
      if (params.get("confirm_password_removal") !== "true") {
        return response({ password_removal_required: true });
      }
      const factor = params.get("second_factor_token");
      if (!factor) {
        return response({ second_factor_required: true, totp_enabled: true });
      }
      return response({ error: "Incorrect authentication code" });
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

    assert.strictEqual(requests[3].get("confirm_password_removal"), "true");
    assert.strictEqual(requests[3].get("second_factor_token"), "654321");
    assert.dom(".code-login-form__password-removal").doesNotExist();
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

  test("shows the second factor form when required", async function (assert) {
    stubCodeRequest();
    pretender.post("/session/login-code/verify", () =>
      response({
        second_factor_required: true,
        totp_enabled: true,
        backup_codes_enabled: false,
      })
    );

    await goToCodeStep();
    await fillIn(".d-otp-input", "123456");

    assert.dom(".code-login-form__second-factor-step").exists();
    assert.dom("#second-factor").exists();
  });

  test("collects a required full name before completing signup", async function (assert) {
    stubCodeRequest();

    const verifyRequests = [];
    pretender.post("/session/login-code/verify", (request) => {
      const params = new URLSearchParams(request.requestBody);
      verifyRequests.push(params);

      if (params.get("name")) {
        return response({
          account_created: true,
          user: { id: 1, username: "jane", avatar_template: "/letter/j.png" },
          can_edit_username: true,
          prefill_username: false,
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
    assert.dom(".code-login-form__complete-step").exists();
  });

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
      .hasText(i18n("code_login.signup_instructions"));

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
