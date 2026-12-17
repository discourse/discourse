import { click, visit } from "@ember/test-helpers";
import { test } from "qunit";
import { cloneJSON } from "discourse/lib/object";
import userFixtures from "discourse/tests/fixtures/user-fixtures";
import formKit from "discourse/tests/helpers/form-kit-helper";
import { acceptance } from "discourse/tests/helpers/qunit-helpers";

acceptance("Email Preferences", function (needs) {
  needs.user();
  needs.settings({
    chat_enabled: true,
  });

  let savedData;
  needs.pretender((server, helper) => {
    server.get("/u/eviltrout.json", () => {
      const json = cloneJSON(userFixtures["/u/eviltrout.json"]);
      json.user.can_edit = true;
      json.user.user_option.plugin_email_options = ["chat_email_frequency"];
      return helper.response(json);
    });
    server.put("/u/eviltrout.json", (request) => {
      savedData = helper.parsePostData(request.requestBody);
      return helper.response({ user: {} });
    });
  });

  test("saves chat_email_frequency", async function (assert) {
    await visit("/u/eviltrout/preferences/emails");
    await formKit().field("chat_email_frequency").select("when_away");
    await click(".save-changes");

    assert.strictEqual(savedData.chat_email_frequency, "when_away");

    await click(".email-preferences__unsubscribe-from-all");
    await click(".save-changes");

    assert.strictEqual(savedData.chat_email_frequency, "never");
  });
});
