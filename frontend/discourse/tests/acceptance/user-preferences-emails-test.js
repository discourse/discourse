import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import dSelect from "discourse/tests/helpers/d-select-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

/** The select inside a preference row. */
function field(setting) {
  return `[data-setting-name='${setting}'] .d-select`;
}

/** The combobox inside a preference row. */
function combobox(setting) {
  return `[data-setting-name='${setting}'] [role='combobox']`;
}

acceptance("User Preferences - Emails | new select controls", function (needs) {
  needs.user();
  needs.settings({ enable_new_select_controls: true });

  let putRequestData;

  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      putRequestData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  needs.hooks.afterEach(() => {
    putRequestData = null;
  });

  test("names each select with its caption and shows the held choice", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");

    assert
      .dom(combobox("user-email-messages-level"))
      .hasAttribute("id", "user-email-messages-level")
      .hasAria("labelledby", "user-email-messages-level-label")
      .hasText(i18n("user.email_level.always"));
    assert
      .dom(combobox("user-email-level"))
      .hasAria("labelledby", "user-email-level-label")
      .hasText(i18n("user.email_level.only_when_away"));
    assert
      .dom(combobox("user-email-previous-replies"))
      .hasAria("labelledby", "user-email-previous-replies-label");
    assert
      .dom(combobox("user-email-digests-frequency"))
      .hasAria("labelledby", "user-email-digests-label")
      .hasText(i18n("user.email_digests.weekly"));
    assert
      .dom("#user-email-digests-label")
      .hasText(i18n("user.email_activity_summary"));
  });

  test("names the mailing list frequency with its section", async function (assert) {
    this.siteSettings.disable_mailing_list_mode = false;

    await visit("/u/eviltrout/preferences/emails");
    await click("[data-setting-name='user-mailing-list-mode-enabled'] input");

    assert
      .dom(combobox("user-mailing-list-mode-options"))
      .hasAria("labelledby", "user-mailing-list-mode-label");
    assert
      .dom("#user-mailing-list-mode-label")
      .hasText(i18n("user.mailing_list_mode.label"));
  });

  test("saves the picked choices", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");
    await dSelect(field("user-email-level")).select(2);
    await dSelect(field("user-email-digests-frequency")).select(1440);

    assert
      .dom(combobox("user-email-level"))
      .hasText(i18n("user.email_level.never"));

    await click(".save-changes");

    assert.strictEqual(putRequestData.email_level, "2");
    assert.strictEqual(putRequestData.digest_after_minutes, "1440");
  });
});
