import { render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import ModalContainer from "discourse/components/modal-container";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import ChatComposerPendingThread from "discourse/plugins/chat/discourse/components/chat/composer/pending-thread";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";
import ChatMessage from "discourse/plugins/chat/discourse/models/chat-message";

module("Component | ChatComposer | app events", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(async function () {
    this.channel = new ChatFabricators(this.owner).channel();
    this.draft = ChatMessage.createDraftMessage(this.channel, {
      user: this.currentUser,
    });
    this.pane = { sending: false };
    this.appEvents = this.owner.lookup("service:app-events");

    await render(
      <template>
        <ChatComposerPendingThread
          @channel={{this.channel}}
          @draft={{this.draft}}
          @pane={{this.pane}}
        />
        <ModalContainer />
      </template>
    );
  });

  test("chat:modify-selection formats the selection", async function (assert) {
    this.appEvents.trigger("chat:modify-selection", new Event("keydown"), {
      type: "bold",
      context: "thread",
    });
    await settled();

    assert.dom(".chat-composer__input").hasValue("**strong text**");
  });

  test("chat:modify-selection ignores other composers", async function (assert) {
    this.appEvents.trigger("chat:modify-selection", new Event("keydown"), {
      type: "bold",
      context: "channel",
    });
    await settled();

    assert.dom(".chat-composer__input").hasValue("");
  });

  test("chat:open-insert-link-modal opens the link modal", async function (assert) {
    this.appEvents.trigger(
      "chat:open-insert-link-modal",
      new Event("keydown"),
      { context: "thread" }
    );
    await settled();

    assert.dom(".upsert-hyperlink-modal").exists();
  });
});
