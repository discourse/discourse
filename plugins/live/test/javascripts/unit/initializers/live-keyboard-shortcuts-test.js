import { focus, triggerKeyEvent } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import { logIn, metaModifier } from "discourse/tests/helpers/qunit-helpers";
import chatKeyboardShortcuts from "discourse/plugins/chat/discourse/initializers/chat-keyboard-shortcuts";
import liveKeyboardShortcuts from "discourse/plugins/live/discourse/initializers/live-keyboard-shortcuts";

function normalizeDeps(value) {
  if (!value) {
    return [];
  }

  return Array.isArray(value) ? value : [value];
}

async function dispatchModE(target = document) {
  let defaultPrevented = false;
  const listener = (event) => {
    defaultPrevented = event.defaultPrevented;
  };
  document.addEventListener("keydown", listener, { once: true });

  try {
    await triggerKeyEvent(target, "keydown", "E", metaModifier);
  } finally {
    document.removeEventListener("keydown", listener);
  }

  return defaultPrevented;
}

async function assertModEBehavior(
  { chatInput, plainTextarea, chatEvents, toggleCameraStub },
  assert
) {
  await focus(chatInput);
  const chatDefaultPrevented = await dispatchModE(chatInput);
  assert.true(
    chatDefaultPrevented,
    "prevents default when triggering code formatting in chat composer"
  );
  assert.deepEqual(
    chatEvents,
    [{ type: "code", context: "channel" }],
    "triggers chat code formatting inside chat composer"
  );
  assert.true(
    toggleCameraStub.notCalled,
    "does not toggle camera inside chat composer"
  );

  chatInput.blur();
  const docDefaultPrevented = await dispatchModE(document);
  assert.true(
    docDefaultPrevented,
    "prevents default when toggling camera outside editors"
  );
  assert.true(
    toggleCameraStub.calledOnce,
    "toggles camera when targeting document outside chat composer"
  );
  assert.strictEqual(
    chatEvents.length,
    1,
    "does not trigger chat code formatting outside chat composer"
  );

  await focus(plainTextarea);
  const plainDefaultPrevented = await dispatchModE(plainTextarea);
  assert.false(
    plainDefaultPrevented,
    "does not intercept Cmd/Ctrl+E in a plain textarea"
  );
  assert.true(
    toggleCameraStub.calledOnce,
    "does not toggle camera inside a plain textarea"
  );
  assert.strictEqual(
    chatEvents.length,
    1,
    "does not trigger chat code formatting inside a plain textarea"
  );
}

module("Live | Unit | Initializer | live-keyboard-shortcuts", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    const user = logIn(this.owner);
    user.has_chat_enabled = true;

    const siteSettings = this.owner.lookup("service:site-settings");
    siteSettings.live_enabled = true;
    siteSettings.chat_enabled = true;

    const keyboardShortcuts = this.owner.lookup("service:keyboard-shortcuts");
    // Boot-time initializers already instantiated these services while logged out,
    // caching @service currentUser as null before logIn() ran.
    keyboardShortcuts.currentUser = user;
    this.owner.lookup("service:chat").currentUser = user;
    keyboardShortcuts.keyTrapper.reset();

    const liveWebrtc = this.owner.lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleCamera").get(() => true);
    this.toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    this.appEvents = this.owner.lookup("service:app-events");
    this.chatEvents = [];
    this.onModifySelection = (_event, payload) => this.chatEvents.push(payload);
    this.appEvents.on("chat:modify-selection", this.onModifySelection);

    const fixture = document.querySelector("#qunit-fixture");
    this.chatInput = document.createElement("textarea");
    this.chatInput.className = "chat-composer__input";
    this.chatInput.dataset.chatComposerContext = "channel";

    this.plainTextarea = document.createElement("textarea");

    fixture.append(this.chatInput, this.plainTextarea);
  });

  hooks.afterEach(function () {
    this.appEvents.off("chat:modify-selection", this.onModifySelection);
    this.chatInput.remove();
    this.plainTextarea.remove();
  });

  test("only depends on core initializers", function (assert) {
    assert.deepEqual(
      normalizeDeps(liveKeyboardShortcuts.before),
      [],
      "declares no before dependencies"
    );
    assert.deepEqual(
      normalizeDeps(liveKeyboardShortcuts.after),
      ["inject-objects"],
      "only depends on core's inject-objects initializer"
    );
  });

  test("handles Cmd/Ctrl+E when chat initializes before live", async function (assert) {
    chatKeyboardShortcuts.initialize(this.owner);
    liveKeyboardShortcuts.initialize(this.owner);

    await assertModEBehavior(this, assert);
  });

  test("handles Cmd/Ctrl+E when live initializes before chat", async function (assert) {
    liveKeyboardShortcuts.initialize(this.owner);
    chatKeyboardShortcuts.initialize(this.owner);

    await assertModEBehavior(this, assert);
  });
});
