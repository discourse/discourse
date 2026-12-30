import { getOwner } from "@ember/owner";
import Service from "@ember/service";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ChatSelectionManager from "discourse/plugins/chat/discourse/components/chat/selection-manager";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module("Component | <Chat::SelectionManager />", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.channel = new ChatFabricators(getOwner(this)).channel();
    this.message = new ChatFabricators(getOwner(this)).message({
      channel: this.channel,
    });
    this.channel.messagesManager.addMessages([this.message]);

    this.pane = getOwner(this).lookup("service:chat-channel-pane");
    this.pane.selectingMessages = true;
  });

  test("renders its actions when the channel is not the active channel", async function (assert) {
    const chat = getOwner(this).lookup("service:chat");
    assert.strictEqual(chat.activeChannel, null, "no active channel is set");

    await render(
      <template>
        <ChatSelectionManager
          @channel={{this.channel}}
          @messagesManager={{this.channel.messagesManager}}
          @pane={{this.pane}}
        />
      </template>
    );

    assert.dom("#chat-quote-btn").exists();
    assert.dom("#chat-copy-btn").exists();
    assert.dom("#chat-delete-btn").exists();
    assert.dom("#chat-cancel-selection-btn").exists();
  });

  test("actions are disabled until messages are selected", async function (assert) {
    await render(
      <template>
        <ChatSelectionManager
          @channel={{this.channel}}
          @messagesManager={{this.channel.messagesManager}}
          @pane={{this.pane}}
        />
      </template>
    );

    assert.dom("#chat-quote-btn").isDisabled();

    this.message.selected = true;
    await settled();

    assert.dom("#chat-quote-btn").isEnabled();
  });

  test("quoting and copying are disabled above the message limit", async function (assert) {
    const fabricators = new ChatFabricators(getOwner(this));
    const messages = Array.from({ length: 200 }, () =>
      fabricators.message({ channel: this.channel })
    );
    messages.forEach((message) => (message.selected = true));
    this.channel.messagesManager.addMessages(messages);

    await render(
      <template>
        <ChatSelectionManager
          @channel={{this.channel}}
          @messagesManager={{this.channel.messagesManager}}
          @pane={{this.pane}}
        />
      </template>
    );

    assert.dom("#chat-quote-btn").isEnabled();
    assert.dom("#chat-copy-btn").isEnabled();

    this.message.selected = true;
    await settled();

    assert.dom("#chat-quote-btn").isDisabled();
    assert.dom("#chat-copy-btn").isDisabled();
  });

  test("a failed quote doesn't open the composer", async function (assert) {
    pretender.post(`/chat/${this.channel.id}/quote`, () => response(400, {}));
    const owner = getOwner(this);
    owner.unregister("service:composer");
    owner.register(
      "service:composer",
      class extends Service {
        focusComposer() {
          assert.step("composer opened");
        }
      }
    );
    this.message.selected = true;

    await render(
      <template>
        <ChatSelectionManager
          @channel={{this.channel}}
          @messagesManager={{this.channel.messagesManager}}
          @pane={{this.pane}}
        />
      </template>
    );
    await click("#chat-quote-btn");

    assert.verifySteps([]);
  });

  test("cancelling clears the selection", async function (assert) {
    this.message.selected = true;

    await render(
      <template>
        <ChatSelectionManager
          @channel={{this.channel}}
          @messagesManager={{this.channel.messagesManager}}
          @pane={{this.pane}}
        />
      </template>
    );

    await click("#chat-cancel-selection-btn");

    assert.false(this.message.selected, "the message is deselected");
    assert.false(this.pane.selectingMessages, "selection mode is exited");
  });
});
