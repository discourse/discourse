import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import { withPluginApi } from "discourse/lib/plugin-api";
import userFixtures from "discourse/tests/fixtures/user-fixtures";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

acceptance("User Preferences - Emails", function (needs) {
  needs.user();
  needs.settings({ disable_mailing_list_mode: false });

  let putRequestData = null;

  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      putRequestData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  needs.hooks.afterEach(() => {
    putRequestData = null;
  });

  test("saving email preferences", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");
    await formKit().field("email_level").select("0");
    await formKit().field("email_in_reply_to").select("true");
    await formKit().field("include_tl0_in_digests").select("true");
    await formKit().field("digest_frequency").select("1440");
    await click(".save-changes");

    assert.deepEqual(putRequestData, {
      digest_after_minutes: "1440",
      email_digests: "true",
      email_in_reply_to: "true",
      email_level: "0",
      email_messages_level: "0",
      email_previous_replies: "2",
      include_tl0_in_digests: "true",
      mailing_list_mode: "false",
    });

    await formKit().field("mailing_list_frequency").select("2");

    assert.true(formKit().field("digest_frequency").isDisabled());
    assert.true(formKit().field("include_tl0_in_digests").isDisabled());

    await click(".save-changes");

    assert.strictEqual(putRequestData.mailing_list_mode, "true");
    assert.strictEqual(putRequestData.mailing_list_mode_frequency, "2");
  });

  test("turning every email off", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");
    await click(".email-preferences__unsubscribe-from-all");

    assert.true(formKit().field("include_tl0_in_digests").isDisabled());
    assert.strictEqual(putRequestData, null, "waits for the user to save");

    await click(".save-changes");

    assert.deepEqual(putRequestData, {
      digest_after_minutes: "10080",
      email_digests: "false",
      email_in_reply_to: "false",
      email_level: "2",
      email_messages_level: "2",
      email_previous_replies: "2",
      include_tl0_in_digests: "false",
      mailing_list_mode: "false",
    });
    assert.dom(".saved").exists();

    await click(".user-nav__preferences-account a");
    await click(".user-nav__preferences-emails a");

    assert.strictEqual(formKit().field("email_level").value(), "2");
    assert.strictEqual(formKit().field("digest_frequency").value(), "0");
    assert.dom(".saved").doesNotExist();
  });

  test("keeping a digest frequency that is no longer offered", async function (assert) {
    const user = cloneJSON(userFixtures["/u/eviltrout.json"]);
    user.user.can_edit = true;
    user.user.user_option.digest_after_minutes = 20160;
    pretender.get("/u/eviltrout.json", () => response(user));

    await visit("/u/eviltrout/preferences/emails");

    assert
      .dom("[data-name='digest_frequency'] option:checked")
      .hasText(i18n("user.email_digests.every_x_days", { count: 14 }));
  });

  test("saving an option a plugin changes outside the form", async function (assert) {
    withPluginApi((api) => {
      api.addSaveableUserOption("plugin_option", { page: "emails" });
      api.renderInOutlet(
        "user-preferences-emails",
        <template>
          <button
            class="plugin-option"
            type="button"
            {{on
              "click"
              (fn (mut @outletArgs.model.user_option.plugin_option) "changed")
            }}
          ></button>
        </template>
      );
    });

    await visit("/u/eviltrout/preferences/emails");
    await click(".plugin-option");
    await click(".save-changes");

    assert.strictEqual(putRequestData.plugin_option, "changed");
  });
});
