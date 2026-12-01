import { getOwner } from "@ember/owner";
import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

module("Unit | Service | chat-channel-composer", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    this.fabricators = new ChatFabricators(getOwner(this));
    this.composer = getOwner(this).lookup("service:chat-channel-composer");
    this.router = getOwner(this).lookup("service:router");
    sinon.stub(this.router, "transitionTo").resolves();
  });

  test("keeps the editor reachable under its previous name", function (assert) {
    const editor = {
      element: document.createElement("textarea"),
      addText() {},
    };
    sinon.spy(editor, "addText");
    this.composer.registerEditor(editor);

    this.composer.textarea.addText("selection", "text");

    assert.true(editor.addText.calledOnceWith("selection", "text"));
    assert.strictEqual(this.composer.textarea.textarea, editor.element);
    assert.strictEqual(this.composer.textarea, this.composer.textarea);
  });

  test("the previous name keeps the members the editor lacks", async function (assert) {
    const element = document.createElement("textarea");
    document.getElementById("ember-testing").append(element);
    this.composer.registerEditor({ element });

    const inputs = [];
    element.addEventListener("input", () => inputs.push(element.value));
    this.composer.textarea.value = "hello";

    assert.deepEqual(
      inputs,
      ["hello"],
      "setting the value notifies the editor"
    );

    element.selectionStart = element.selectionEnd = 0;
    this.composer.textarea.ensureCaretAtEnd();
    this.composer.textarea.refreshHeight();
    await settled();

    assert.strictEqual(element.selectionStart, 5);
    assert.true(element.style.height.endsWith("px"));

    element.focus();
    this.composer.textarea.blur();
    await settled();

    assert.notStrictEqual(document.activeElement, element);
    element.remove();
  });

  test("replying to a broadcasted copy joins its thread instead of rooting a new one", async function (assert) {
    const channel = this.fabricators.channel();
    channel.threadingEnabled = true;
    const thread = this.fabricators.thread({ id: 42, channel });
    channel.threadsManager.add(channel, thread);
    // a broadcasted copy is serialized with thread_id and no thread object
    const message = this.fabricators.message({
      channel,
      broadcasted: true,
      thread_id: 42,
    });

    let created = false;
    pretender.post("/chat/api/channels/*/threads", () => {
      created = true;
      return response(200, { id: 99 });
    });

    await this.composer.replyTo(message);

    assert.false(created, "no thread is rooted on the broadcasted copy");
    assert.strictEqual(message.thread, thread, "joins the thread of the copy");
    assert.true(
      this.router.transitionTo.calledWith(
        "chat.channel.thread",
        ...thread.routeModels
      ),
      "opens that thread"
    );
  });

  test("replying to a message with no thread creates one", async function (assert) {
    const channel = this.fabricators.channel();
    channel.threadingEnabled = true;
    const message = this.fabricators.message({ channel });

    pretender.post("/chat/api/channels/*/threads", () =>
      response(200, { id: 99, title: "New thread" })
    );

    await this.composer.replyTo(message);

    assert.strictEqual(
      message.thread?.id,
      99,
      "roots a new thread on the message"
    );
    assert.true(
      this.router.transitionTo.calledWith(
        "chat.channel.thread",
        ...message.thread.routeModels
      ),
      "opens the new thread"
    );
  });
});
