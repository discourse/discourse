import { getOwner } from "@ember/owner";
import {
  click,
  fillIn,
  find,
  focus,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

async function dispatchShortcut(key, target = document) {
  let defaultPrevented = false;
  const listener = (event) => {
    defaultPrevented = event.defaultPrevented;
  };
  document.addEventListener("keydown", listener, { once: true });

  try {
    await triggerKeyEvent(target, "keydown", key, metaModifier);
  } finally {
    document.removeEventListener("keydown", listener);
  }

  return defaultPrevented;
}

acceptance("Live | Keyboard shortcuts", function (needs) {
  needs.user();
  needs.settings({ live_enabled: true });

  needs.pretender((server, helper) => {
    server.get("/live/rooms.json", () =>
      helper.response({ rooms: [], can_create_room: false })
    );
  });

  test("adds Live shortcuts to the keyboard shortcuts help modal", async function (assert) {
    await visit("/");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));

    assert
      .dom(".shortcut-category-live h2")
      .hasText("Live", "renders the Live shortcuts section");
    assert
      .dom(".shortcut-category-live tbody tr")
      .exists({ count: 2 }, "lists the Live mute and camera shortcuts");
    assert
      .dom(".shortcut-category-live tbody")
      .includesText(
        "Mute or unmute microphone",
        "shows the mute shortcut description"
      )
      .includesText(
        "Turn camera on or off",
        "shows the camera shortcut description"
      );
    assert
      .dom(
        ".shortcut-category-live tbody tr:first-child .shortcut-key .d-shortcut__key"
      )
      .exists({ count: 2 }, "renders the modifier and D key cap");
    assert
      .dom(
        ".shortcut-category-live tbody tr:first-child .shortcut-key .d-shortcut__key:last-child"
      )
      .hasText("D", "renders the D key cap");
    assert
      .dom(
        ".shortcut-category-live tbody tr:last-child .shortcut-key .d-shortcut__key"
      )
      .exists({ count: 2 }, "renders the modifier and E key cap");
    assert
      .dom(
        ".shortcut-category-live tbody tr:last-child .shortcut-key .d-shortcut__key:last-child"
      )
      .hasText("E", "renders the E key cap");
  });

  test("toggles microphone mute while connected to a call", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleMute").get(() => true);
    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");

    const defaultPrevented = await dispatchShortcut("D");

    assert.true(defaultPrevented, "prevents the browser bookmark shortcut");
    assert.true(
      toggleMuteStub.calledOnce,
      "toggles microphone mute when connected"
    );
  });

  test("works globally while typing in the composer", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".topic-post[data-post-number='1'] button.reply");
    await focus(".d-editor-input");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleMute").get(() => true);
    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");

    const defaultPrevented = await dispatchShortcut("D", ".d-editor-input");

    assert.true(
      defaultPrevented,
      "prevents the browser bookmark shortcut from an editor input"
    );
    assert.true(
      toggleMuteStub.calledOnce,
      "toggles microphone mute while typing in the composer"
    );
  });

  test("ignores key repeat while keeping the browser shortcut suppressed", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleMute").get(() => true);
    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");

    const event = new KeyboardEvent("keydown", {
      key: "d",
      keyCode: 68,
      which: 68,
      bubbles: true,
      cancelable: true,
      repeat: true,
      ...metaModifier,
    });
    document.dispatchEvent(event);

    assert.true(
      event.defaultPrevented,
      "suppresses repeated keydown events while in a call"
    );
    assert.true(
      toggleMuteStub.notCalled,
      "does not repeatedly toggle mute while the key is held"
    );
  });

  test("passes through when not in an active call or when PTT is enabled", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");

    const inactivePrevented = await dispatchShortcut("D");
    assert.false(
      inactivePrevented,
      "leaves browser shortcut intact when not in a call"
    );
    assert.true(
      toggleMuteStub.notCalled,
      "does not toggle mute outside a call"
    );

    liveWebrtc.activeRoomId = 1;
    liveWebrtc.pttEnabled = true;

    const pttPrevented = await dispatchShortcut("D");
    assert.false(
      pttPrevented,
      "leaves browser shortcut intact when Push to Talk is enabled"
    );
    assert.true(
      toggleMuteStub.notCalled,
      "does not toggle mute when Push to Talk controls the mic"
    );
  });

  test("toggles camera while connected to a call with camera permission", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleCamera").get(() => true);
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    const defaultPrevented = await dispatchShortcut("E");

    assert.true(
      defaultPrevented,
      "prevents the default browser shortcut when toggling camera"
    );
    assert.true(
      toggleCameraStub.calledOnce,
      "toggles camera when connected with permission"
    );
  });

  test("does not toggle camera inside editors or contenteditable elements", async function (assert) {
    await visit("/t/internationalization-localization/280");
    await click(".topic-post[data-post-number='1'] button.reply");
    await fillIn(".d-editor-input", "hello");
    await focus(".d-editor-input");

    const textarea = find(".d-editor-input");
    textarea.selectionStart = 0;
    textarea.selectionEnd = 5;

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleCamera").get(() => true);
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    await triggerKeyEvent(textarea, "keydown", "E", metaModifier);

    assert.true(
      toggleCameraStub.notCalled,
      "does not toggle camera while typing in the composer"
    );
    assert
      .dom(".d-editor-input")
      .hasValue("`hello`", "preserves the composer code formatting shortcut");

    const editable = document.createElement("div");
    editable.setAttribute("contenteditable", "true");
    editable.tabIndex = 0;
    document.querySelector("#qunit-fixture").appendChild(editable);

    try {
      await focus(editable);
      const editablePrevented = await dispatchShortcut("E", editable);

      assert.false(
        editablePrevented,
        "does not intercept the shortcut inside a contenteditable element"
      );
      assert.true(
        toggleCameraStub.notCalled,
        "does not toggle camera inside contenteditable"
      );
    } finally {
      editable.remove();
    }
  });

  test("ignores camera key repeat while keeping the browser shortcut suppressed", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleCamera").get(() => true);
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    const event = new KeyboardEvent("keydown", {
      key: "e",
      keyCode: 69,
      which: 69,
      bubbles: true,
      cancelable: true,
      repeat: true,
      ...metaModifier,
    });
    document.dispatchEvent(event);

    assert.true(
      event.defaultPrevented,
      "suppresses repeated camera keydown events while in a call"
    );
    assert.true(
      toggleCameraStub.notCalled,
      "does not repeatedly toggle camera while the key is held"
    );
  });

  test("passes camera shortcut through when not in an active call", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    const defaultPrevented = await dispatchShortcut("E");

    assert.false(
      defaultPrevented,
      "leaves browser shortcut intact when not in a call"
    );
    assert.true(
      toggleCameraStub.notCalled,
      "does not toggle camera outside a call"
    );
  });

  test("passes camera shortcut through when browser camera permission is not granted, unless camera is already active", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    liveWebrtc.activeRoomId = 1;
    liveWebrtc.cameraPermissionGranted = false;
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    const withoutPermissionPrevented = await dispatchShortcut("E");
    assert.false(
      withoutPermissionPrevented,
      "leaves browser shortcut intact when camera permission is not granted"
    );
    assert.true(
      toggleCameraStub.notCalled,
      "does not toggle camera without browser camera permission"
    );

    sinon.stub(liveWebrtc, "localVideoKind").get(() => "camera");

    const activeCameraPrevented = await dispatchShortcut("E");
    assert.true(
      activeCameraPrevented,
      "intercepts shortcut when camera is already active"
    );
    assert.true(
      toggleCameraStub.calledOnce,
      "still allows turning off an active camera via shortcut"
    );
  });
});

acceptance("Live | Keyboard shortcuts | With chat", function (needs) {
  needs.user({ has_chat_enabled: true });
  needs.settings({ live_enabled: true, chat_enabled: true });

  needs.pretender((server, helper) => {
    server.get("/live/rooms.json", () =>
      helper.response({ rooms: [], can_create_room: false })
    );
    server.get("/chat/api/me/channels", () =>
      helper.response({
        direct_message_channels: [],
        public_channels: [],
        meta: { message_bus_last_ids: {} },
        tracking: {},
      })
    );
  });

  test("preserves chat code formatting inside chat composer and toggles camera outside", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleCamera").get(() => true);
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");

    const appEvents = getOwner(this).lookup("service:app-events");
    const chatEvents = [];
    const onModifySelection = (_event, payload) => chatEvents.push(payload);
    appEvents.on("chat:modify-selection", onModifySelection);

    const chatInput = document.createElement("textarea");
    chatInput.className = "chat-composer__input";
    chatInput.dataset.chatComposerContext = "channel";
    document.querySelector("#qunit-fixture").appendChild(chatInput);

    try {
      await triggerKeyEvent(chatInput, "keydown", "E", metaModifier);
      assert.strictEqual(
        chatEvents.length,
        1,
        "triggers chat code formatting when targeting an unfocused chat composer"
      );
      assert.strictEqual(chatEvents[0].type, "code");
      assert.true(
        toggleCameraStub.notCalled,
        "does not toggle camera when targeting an unfocused chat composer"
      );

      await focus(chatInput);
      await triggerKeyEvent(chatInput, "keydown", "E", metaModifier);
      assert.strictEqual(
        chatEvents.length,
        2,
        "triggers chat code formatting when chat composer is focused"
      );
      assert.strictEqual(chatEvents[1].type, "code");
      assert.true(
        toggleCameraStub.notCalled,
        "does not toggle camera when chat composer is focused"
      );

      chatInput.blur();
      const defaultPrevented = await dispatchShortcut("E");
      assert.true(
        defaultPrevented,
        "prevents browser shortcut when toggling camera outside chat composer"
      );
      assert.true(
        toggleCameraStub.calledOnce,
        "toggles camera outside chat composer"
      );
      assert.strictEqual(
        chatEvents.length,
        2,
        "does not fire chat code formatting outside chat composer"
      );
    } finally {
      appEvents.off("chat:modify-selection", onModifySelection);
      chatInput.remove();
    }
  });
});

acceptance("Live | Keyboard shortcuts | Disabled", function (needs) {
  needs.user();
  needs.settings({ live_enabled: false });

  test("does not register Live shortcuts when Live is disabled", async function (assert) {
    await visit("/");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));

    assert
      .dom(".shortcut-category-live")
      .doesNotExist("omits the Live shortcuts section when disabled");
  });
});
