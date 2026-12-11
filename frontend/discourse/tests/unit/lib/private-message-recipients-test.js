import { module, test } from "qunit";
import sinon from "sinon";
import privateMessageRecipients from "discourse/lib/private-message-recipients";
import { i18n } from "discourse-i18n";

module("Unit | Lib | private-message-recipients", function () {
  test("warns about unavailable direct addresses without revealing group coverage", async function (assert) {
    const topic = {
      reload: sinon.stub().resolves(),
      details: {
        allowed_users: [{ username: "unavailable" }],
        allowed_groups: [{ name: "team" }],
        reply_direct_usernames: ["sender"],
        reply_unavailable_usernames: ["unavailable"],
      },
    };
    const dialog = { yesNoConfirm: sinon.stub().resolves(true) };

    assert.strictEqual(
      await privateMessageRecipients(topic, dialog),
      "sender,team"
    );
    assert.true(
      dialog.yesNoConfirm.calledOnceWithExactly({
        message: i18n("private_message_info.unavailable_direct_recipients", {
          usernames: "unavailable",
        }),
      })
    );

    dialog.yesNoConfirm.resolves(false);
    assert.strictEqual(
      await privateMessageRecipients(topic, dialog),
      null,
      "cancelling does not select recipients"
    );
  });
});
