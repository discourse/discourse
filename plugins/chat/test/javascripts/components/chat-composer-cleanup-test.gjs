import { tracked } from "@glimmer/tracking";
import { isDestroyed } from "@ember/destroyable";
import { getOwner } from "@ember/owner";
import { clearRender, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import DAutocompleteModifier from "discourse/ui-kit/modifiers/d-autocomplete";
import ChatComposerChannel from "discourse/plugins/chat/discourse/components/chat/composer/channel";
import ChatChannel from "discourse/plugins/chat/discourse/components/chat-channel";
import ChatThread from "discourse/plugins/chat/discourse/components/chat-thread";
import ChatFabricators from "discourse/plugins/chat/discourse/lib/fabricators";

function deferredRequest() {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  const abortSpy = sinon.spy();
  promise.abort = abortSpy;

  return { promise, resolve, reject, abortSpy };
}

module("Component | ChatComposer | cleanup on unmount", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.fabricators = new ChatFabricators(getOwner(this));
    this.channel = this.fabricators.channel({
      id: 1,
      meta: { can_join_chat_channel: false },
    });
    this.channel.currentUserMembership = { following: true };

    this.messagePayload = {
      id: 42,
      message: "Hello world",
      cooked: "<p>Hello world</p>",
      created_at: "2020-08-04T15:00:00.000Z",
      user: { id: 1, username: "acting_user" },
    };

    pretender.get("/emojis.json", () => response({}));
    pretender.get("/chat/emojis.json", () => response({}));
    pretender.get("/chat/api/me/channels", () =>
      response({
        direct_message_channels: [],
        public_channels: [],
      })
    );
    pretender.get("/chat/api/channels/1/messages", () =>
      response({
        messages: [this.messagePayload],
        meta: {
          can_delete_self: true,
          can_load_more_future: false,
          can_load_more_past: false,
        },
      })
    );
    pretender.get("/chat/api/channels/1/threads/1/messages", () =>
      response({
        messages: [this.messagePayload],
        meta: {
          can_delete_self: true,
          can_load_more_future: false,
          can_load_more_past: false,
        },
      })
    );
    pretender.put("/chat/api/channels/1/read", () => response({}));
    pretender.post("/chat/api/channels/1/drafts", () => response({}));
    pretender.post("/chat/api/channels/1/threads/1/drafts", () => response({}));
  });

  hooks.afterEach(function () {
    sinon.restore();
  });

  test("destroys autocomplete modifiers and removes document click listeners", async function (assert) {
    const setupSpy = sinon.spy(DAutocompleteModifier, "setupAutocomplete");
    const addListenerSpy = sinon.spy(document, "addEventListener");
    const removeListenerSpy = sinon.spy(document, "removeEventListener");

    await render(
      <template><ChatComposerChannel @channel={{this.channel}} /></template>
    );

    const modifiers = setupSpy.returnValues;
    assert.strictEqual(modifiers.length, 3, "sets up 3 autocomplete modifiers");

    const addedClickHandlers = addListenerSpy
      .getCalls()
      .filter((call) => call.args[0] === "click")
      .map((call) => call.args[1]);

    for (const modifier of modifiers) {
      assert.false(isDestroyed(modifier), "modifier is alive while mounted");
      assert.true(
        addedClickHandlers.includes(modifier.handleGlobalClick),
        "registers global click listener"
      );
    }

    await clearRender();

    const removedClickHandlers = removeListenerSpy
      .getCalls()
      .filter((call) => call.args[0] === "click")
      .map((call) => call.args[1]);

    for (const modifier of modifiers) {
      assert.true(
        isDestroyed(modifier),
        "destroys autocomplete modifier on unmount"
      );
      assert.strictEqual(
        modifier.targetElement,
        null,
        "clears targetElement reference"
      );
      assert.true(
        removedClickHandlers.includes(modifier.handleGlobalClick),
        "removes global click listener on unmount"
      );
    }
  });

  test("removes paste listener and clears composer service references without clobbering newer composer", async function (assert) {
    const composerService = this.owner.lookup("service:chat-channel-composer");
    const scrollerA = document.createElement("div");
    const scrollerB = document.createElement("div");
    const showA = tracked(true);
    const showB = tracked(false);

    await render(
      <template>
        {{#if showA.value}}
          <ChatComposerChannel
            @channel={{this.channel}}
            @scroller={{scrollerA}}
          />
        {{/if}}
        {{#if showB.value}}
          <ChatComposerChannel
            @channel={{this.channel}}
            @scroller={{scrollerB}}
          />
        {{/if}}
      </template>
    );

    const firstInteractor = composerService.textarea;
    const firstTextarea = firstInteractor.textarea;
    const firstPasteHandler = firstInteractor.textManipulation.paste;
    const removeTextareaSpy = sinon.spy(firstTextarea, "removeEventListener");

    assert.strictEqual(
      composerService.scroller,
      scrollerA,
      "sets service scroller on mount"
    );

    showA.value = false;
    await settled();

    assert.true(
      isDestroyed(firstInteractor),
      "destroys textarea interactor on unmount"
    );
    assert.strictEqual(
      firstInteractor.textarea,
      null,
      "clears textarea reference on interactor teardown"
    );
    assert.true(
      removeTextareaSpy.calledWith("paste", firstPasteHandler),
      "removes paste listener from textarea"
    );
    assert.strictEqual(
      composerService.textarea,
      null,
      "clears service textarea on unmount"
    );
    assert.strictEqual(
      composerService.scroller,
      null,
      "clears service scroller on unmount"
    );

    showA.value = true;
    await settled();
    const secondInteractor = composerService.textarea;
    assert.strictEqual(
      composerService.scroller,
      scrollerA,
      "registers first scroller on remount"
    );

    showB.value = true;
    await settled();
    const thirdInteractor = composerService.textarea;
    assert.notStrictEqual(
      thirdInteractor,
      secondInteractor,
      "creates a new interactor for the newer composer"
    );
    assert.strictEqual(
      composerService.scroller,
      scrollerB,
      "updates service scroller to the newer composer"
    );

    showA.value = false;
    await settled();

    assert.true(
      isDestroyed(secondInteractor),
      "destroys replaced composer interactor"
    );
    assert.strictEqual(
      composerService.textarea,
      thirdInteractor,
      "preserves newer composer textarea"
    );
    assert.strictEqual(
      composerService.scroller,
      scrollerB,
      "preserves newer composer scroller"
    );
  });

  test("clears channel messagesManager on unmount and guards overlapping transitions", async function (assert) {
    const showA = tracked(true);
    const showB = tracked(false);
    const composerService = this.owner.lookup("service:chat-channel-composer");

    await render(
      <template>
        {{#if showA.value}}
          <ChatChannel @channel={{this.channel}} />
        {{/if}}
        {{#if showB.value}}
          <ChatChannel @channel={{this.channel}} />
        {{/if}}
      </template>
    );

    assert.strictEqual(
      this.channel.messagesManager.messages.length,
      1,
      "channel loaded messages while mounted"
    );

    showB.value = true;
    await settled();

    showA.value = false;
    await settled();

    assert.strictEqual(
      this.channel.messagesManager.messages.length,
      1,
      "overlapping unmount does not clear newer channel's messages"
    );

    showB.value = false;
    await settled();

    assert.strictEqual(
      this.channel.messagesManager.messages.length,
      0,
      "clears messagesManager when owning ChatChannel unmounts"
    );
    assert.strictEqual(
      composerService.textarea,
      null,
      "clears channel composer textarea when ChatChannel unmounts"
    );
    assert.strictEqual(
      composerService.scroller,
      null,
      "clears channel composer scroller when ChatChannel unmounts"
    );
  });

  test("clears thread messagesManager on unmount", async function (assert) {
    this.thread = this.fabricators.thread({
      id: 1,
      channel: this.channel,
    });
    const threadComposerService = this.owner.lookup(
      "service:chat-thread-composer"
    );

    await render(<template><ChatThread @thread={{this.thread}} /></template>);

    assert.strictEqual(
      this.thread.messagesManager.messages.length,
      1,
      "thread loaded messages while mounted"
    );

    await clearRender();

    assert.strictEqual(
      this.thread.messagesManager.messages.length,
      0,
      "clears messagesManager when ChatThread unmounts"
    );
    assert.strictEqual(
      threadComposerService.textarea,
      null,
      "clears thread composer textarea when ChatThread unmounts"
    );
    assert.strictEqual(
      threadComposerService.scroller,
      null,
      "clears thread composer scroller when ChatThread unmounts"
    );
  });

  test("aborts in-flight channel load and ignores late response on unmount", async function (assert) {
    this.channel.currentUserMembership = {
      following: true,
      lastReadMessageId: 42,
    };
    const deferred = deferredRequest();
    const chatApi = this.owner.lookup("service:chat-api");
    sinon.stub(chatApi, "channelMessages").returns(deferred.promise);

    await render(
      <template><ChatChannel @channel={{this.channel}} /></template>
    );
    await clearRender();

    assert.true(
      deferred.abortSpy.calledOnce,
      "aborts in-flight channel messages request on unmount"
    );

    deferred.resolve({
      messages: [this.messagePayload],
      meta: {
        can_load_more_future: false,
        can_load_more_past: false,
      },
    });
    await settled();

    assert.strictEqual(
      this.channel.messagesManager.messages.length,
      0,
      "does not repopulate channel messagesManager after unmount"
    );
  });

  test("aborts in-flight thread load and ignores late response on unmount", async function (assert) {
    this.thread = this.fabricators.thread({
      id: 1,
      channel: this.channel,
    });
    const deferred = deferredRequest();
    const chatApi = this.owner.lookup("service:chat-api");
    sinon.stub(chatApi, "channelThreadMessages").returns(deferred.promise);

    await render(<template><ChatThread @thread={{this.thread}} /></template>);
    await clearRender();

    assert.true(
      deferred.abortSpy.calledOnce,
      "aborts in-flight thread messages request on unmount"
    );

    deferred.resolve({
      messages: [this.messagePayload],
      meta: {
        can_load_more_future: false,
        can_load_more_past: false,
      },
    });
    await settled();

    assert.strictEqual(
      this.thread.messagesManager.messages.length,
      0,
      "does not repopulate thread messagesManager after unmount"
    );
  });

  test("ignores stale channel load when an overlapping mount takes ownership", async function (assert) {
    const firstDeferred = deferredRequest();
    const chatApi = this.owner.lookup("service:chat-api");
    const channelMessagesStub = sinon.stub(chatApi, "channelMessages");
    channelMessagesStub.onFirstCall().returns(firstDeferred.promise);
    channelMessagesStub.onSecondCall().resolves({
      messages: [
        {
          ...this.messagePayload,
          id: 99,
          message: "Newer",
        },
      ],
      meta: {
        can_load_more_future: false,
        can_load_more_past: false,
      },
    });

    const showA = tracked(true);
    const showB = tracked(false);

    await render(
      <template>
        {{#if showA.value}}
          <ChatChannel @channel={{this.channel}} />
        {{/if}}
        {{#if showB.value}}
          <ChatChannel @channel={{this.channel}} />
        {{/if}}
      </template>
    );

    showB.value = true;
    await settled();

    firstDeferred.resolve({
      messages: [this.messagePayload],
      meta: {
        can_load_more_future: false,
        can_load_more_past: false,
      },
    });
    await settled();

    assert.deepEqual(
      this.channel.messagesManager.messages.map((m) => m.id),
      [99],
      "preserves newer channel mount messages when stale request resolves"
    );

    showA.value = false;
    showB.value = false;
    await settled();
  });
});
