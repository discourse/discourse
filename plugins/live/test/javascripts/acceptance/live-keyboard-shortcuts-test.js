import { getOwner } from "@ember/owner";
import { click, focus, triggerKeyEvent, visit } from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";

async function dispatchMuteShortcut(target = document) {
  let defaultPrevented = false;
  const listener = (event) => {
    defaultPrevented = event.defaultPrevented;
  };
  document.addEventListener("keydown", listener, { once: true });

  try {
    await triggerKeyEvent(target, "keydown", "D", metaModifier);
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

  test("adds the mute shortcut to the keyboard shortcuts help modal", async function (assert) {
    await visit("/");
    await triggerKeyEvent(document, "keypress", "?".charCodeAt(0));

    assert
      .dom(".shortcut-category-live h2")
      .hasText("Live", "renders the Live shortcuts section");
    assert
      .dom(".shortcut-category-live tbody tr")
      .exists({ count: 1 }, "lists the Live mute shortcut");
    assert
      .dom(".shortcut-category-live tbody")
      .includesText(
        "Mute or unmute microphone",
        "shows the shortcut description"
      );
    assert
      .dom(".shortcut-category-live .shortcut-key .d-shortcut__key")
      .exists({ count: 2 }, "renders the modifier and key cap");
    assert
      .dom(".shortcut-category-live .shortcut-key .d-shortcut__key:last-child")
      .hasText("D", "renders the D key cap");
  });

  test("toggles microphone mute while connected to a call", async function (assert) {
    await visit("/");

    const liveWebrtc = getOwner(this).lookup("service:live-webrtc");
    sinon.stub(liveWebrtc, "canToggleMute").get(() => true);
    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");

    const defaultPrevented = await dispatchMuteShortcut();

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

    const defaultPrevented = await dispatchMuteShortcut(".d-editor-input");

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

    const inactivePrevented = await dispatchMuteShortcut();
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

    const pttPrevented = await dispatchMuteShortcut();
    assert.false(
      pttPrevented,
      "leaves browser shortcut intact when Push to Talk is enabled"
    );
    assert.true(
      toggleMuteStub.notCalled,
      "does not toggle mute when Push to Talk controls the mic"
    );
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
