import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import userFixtures from "discourse/tests/fixtures/user-fixtures";
import dSelect from "discourse/tests/helpers/d-select-helper";
import {
  acceptance,
  updateCurrentUser,
} from "discourse/tests/helpers/qunit-helpers";
import selectKit from "discourse/tests/helpers/select-kit-helper";
import { i18n } from "discourse-i18n";

acceptance("Email Preferences", function (needs) {
  needs.user();
  needs.settings({
    chat_enabled: true,
  });

  let savedData;
  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      savedData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  test("saves chat_email_frequency when saving email preferences", async function (assert) {
    updateCurrentUser({
      user_option: {
        chat_email_frequency: "when_away",
      },
    });

    await visit("/u/eviltrout/preferences/emails");

    const dropdown = selectKit("#user_chat_email_frequency");
    await dropdown.expand();
    await dropdown.selectRowByValue("never");

    await click(".save-changes");

    assert.strictEqual(
      savedData.chat_email_frequency,
      "never",
      "chat_email_frequency is included in saved data"
    );
  });
});

acceptance("Email Preferences | new select controls", function (needs) {
  needs.user();
  needs.settings({ chat_enabled: true, enable_new_select_controls: true });

  let savedData;
  needs.pretender((server, helper) => {
    server.put("/u/eviltrout.json", (request) => {
      savedData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  test("names the chat email frequency with its caption and saves the pick", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");

    assert
      .dom("#user_chat_email_frequency")
      .hasAttribute("role", "combobox")
      .hasAria("labelledby", "user_chat_email_frequency_label");

    await dSelect(
      "[data-setting-name='user_chat_email_frequency'] .d-select"
    ).select("when_away");
    assert
      .dom("#user_chat_email_frequency")
      .hasText(i18n("chat.email_frequency.when_away"));

    await click(".save-changes");

    assert.strictEqual(savedData.chat_email_frequency, "when_away");
  });
});

acceptance(
  "Chat notification preferences | new select controls",
  function (needs) {
    needs.user();
    needs.settings({ chat_enabled: true, enable_new_select_controls: true });

    let savedData;
    needs.pretender((server, helper) => {
      server.get("/u/eviltrout.json", () => {
        const json = cloneJSON(userFixtures["/u/eviltrout.json"]);
        json.user.can_edit = true;
        json.user.user_option.chat_enabled = true;
        return helper.response(json);
      });
      server.put("/u/eviltrout.json", (request) => {
        savedData = helper.parsePostData(request.requestBody);
        return helper.response({ user: {} });
      });
    });

    test("names the sound and indicator selects, and saves the picks", async function (assert) {
      await visit("/u/eviltrout/preferences/notifications");

      assert
        .dom(".chat-sound[role='combobox']")
        .hasAria("labelledby", "chat-sound-label");
      assert
        .dom(".chat-header-indicator-preference[role='combobox']")
        .hasAria("labelledby", "chat-header-indicator-preference-label");

      await dSelect(".chat-header-indicator-preference").select("never");
      await click(".save-changes");

      assert.strictEqual(savedData.chat_header_indicator_preference, "never");
    });

    test("offers no sound as its own first option", async function (assert) {
      await visit("/u/eviltrout/preferences/notifications");
      await dSelect(".chat-sound").open();

      assert
        .dom(".d-select__option.--none")
        .hasText(i18n("chat.sounds.none"), "the none row comes first");
    });
  }
);
