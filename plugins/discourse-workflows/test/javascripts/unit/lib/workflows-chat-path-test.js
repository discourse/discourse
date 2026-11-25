import { module, test } from "qunit";
import workflowChatPath from "discourse/plugins/discourse-workflows/admin/lib/workflows/workflow-chat-path";

module("Unit | Utility | workflows chat path", function () {
  test("builds the launch page of a chat trigger", function (assert) {
    assert.strictEqual(
      workflowChatPath(7, "chat-1"),
      "/workflows/chat/7/chat-1"
    );
  });

  test("encodes an imported node id and flags the draft", function (assert) {
    assert.strictEqual(
      workflowChatPath(7, "a node/1", { draft: true }),
      "/workflows/chat/7/a%20node%2F1?draft=true"
    );
  });
});
