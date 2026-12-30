import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import {
  clearRender,
  click,
  render,
  settled,
  triggerEvent,
  waitUntil,
} from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import { formatShortcut } from "discourse/lib/shortcut-format";
import { polyfillPromiseWithResolvers } from "discourse/polyfills";
import { capabilities } from "discourse/services/capabilities";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";
import LiveCallWidget from "discourse/plugins/live/discourse/components/live/call-widget";

class LiveRoomsStub extends Service {
  @tracked rooms = [];

  roomById(id) {
    return this.rooms.find((room) => Number(room.id) === Number(id));
  }

  setParticipants(roomId, participants) {
    this.rooms = this.rooms.map((room) => {
      if (Number(room.id) !== Number(roomId)) {
        return room;
      }

      return { ...room, active_participants: participants };
    });
  }

  isParticipantSpeaking() {
    return false;
  }
}

class LiveWebrtcStub extends Service {
  @tracked activeRoomId = 1;
  @tracked audioEnabled = true;
  @tracked callWidgetHidden = false;
  @tracked cameraPermissionGranted = true;
  @tracked deafened = false;
  @tracked localVideoKind = null;
  @tracked pttEnabled = false;
  @tracked subtitlesEnabled = false;
  @tracked subtitlesLoading = false;
  @tracked subtitlesProgress = null;
  @tracked captions = [];

  screenShareSupported = false;
  subtitlesAvailable = false;
  watchingCalls = [];
  videoStreams = new Map();
  leaveCalls = [];

  get activeRoom() {
    return this.liveRooms.roomById(this.activeRoomId);
  }

  get canToggleCamera() {
    return (
      !!this.activeRoomId &&
      (this.localVideoKind === "camera" ||
        (this.cameraPermissionGranted &&
          this.canPublishCamera(this.activeRoomId)))
    );
  }

  videoAllowedIn() {
    return true;
  }

  screenShareAllowedIn() {
    return true;
  }

  canPublishCamera() {
    return true;
  }

  canPublishScreen() {
    return true;
  }

  connectionStateFor() {
    return "connected";
  }

  canDiagnoseConnection() {
    return false;
  }

  isTranscribingRoom() {
    return false;
  }

  isRecordingLocally() {
    return false;
  }

  captionsFor(roomId) {
    return this.captions.filter(
      (caption) => Number(caption.roomId) === Number(roomId)
    );
  }

  remoteStreamFor(roomId, userId) {
    return this.videoStreams.get(`${roomId}:${userId}`);
  }

  acquireVideoWatch(roomId, { keepVideo } = {}) {
    this.setWatching(roomId, true);
    return () => this.setWatching(roomId, false, { keepVideo });
  }

  setWatching(roomId, watching, options = {}) {
    this.watchingCalls.push({ roomId, watching, options });
  }

  attachVideoStream() {}
  toggleMute() {}
  toggleDeafen() {}
  toggleCamera() {}
  toggleScreenShare() {}
  leave(room) {
    this.leaveCalls.push(room);
  }
}

class RouterStub extends Service {
  @tracked currentURL = "/latest";
  @tracked currentRoute = null;

  transitionTo() {}
}

/**
 * Runs `callback` as on Safari before 17.4, where core's polyfill supplies
 * `Promise.withResolvers` in place of a native method.
 */
async function withPolyfilledPromiseWithResolvers(callback) {
  const descriptor = Object.getOwnPropertyDescriptor(Promise, "withResolvers");
  delete Promise.withResolvers;
  polyfillPromiseWithResolvers();
  try {
    await callback();
  } finally {
    Object.defineProperty(Promise, "withResolvers", descriptor);
  }
}

module("Integration | Component | live/call-widget", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser = logIn(this.owner);

    this.owner.unregister("service:live-rooms");
    this.owner.register("service:live-rooms", LiveRoomsStub);
    this.owner.unregister("service:live-webrtc");
    this.owner.register("service:live-webrtc", LiveWebrtcStub);
    this.owner.unregister("service:router");
    this.owner.register("service:router", RouterStub);

    this.liveRooms = this.owner.lookup("service:live-rooms");
    this.liveWebrtc = this.owner.lookup("service:live-webrtc");
    this.liveWebrtc.liveRooms = this.liveRooms;

    this.liveRooms.rooms = [
      {
        id: 1,
        slug: "test-room",
        name: "Test Room",
        video_enabled: true,
        // Makes the chat button eligible, so the extra-minimized test's exact
        // control count guards against it leaking into that mode.
        chat_available: true,
        active_participants: [
          {
            id: this.currentUser.id,
            username: this.currentUser.username,
            avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
          },
        ],
      },
    ];
  });

  test("renders the call controls on browsers without a native Promise.withResolvers", async function (assert) {
    await withPolyfilledPromiseWithResolvers(() =>
      render(<template><LiveCallWidget /></template>)
    );

    assert.dom(".live-call-controls__mic-combo").exists();
  });

  test("offers the agent invitation in the widget room menu", async function (assert) {
    this.owner.lookup("service:site").set("live_livekit_agent_bot_id", -2);
    Object.assign(this.liveRooms.rooms[0], {
      public: true,
      expected_transport: "livekit",
    });
    await render(<template><LiveCallWidget /></template>);
    await click("button[data-identifier='live-widget-room-menu']");
    assert.dom(".live-invite-agent").hasText("Invite LiveKit agent");
  });

  test("keeps video watching and participant tiles live in widget mode", async function (assert) {
    await render(<template><LiveCallWidget /></template>);

    assert.deepEqual(
      this.liveWebrtc.watchingCalls.at(-1),
      { roomId: 1, watching: true, options: {} },
      "marks the room watched while the widget is visible"
    );

    this.liveWebrtc.videoStreams.set("1:2", { id: "bob-video" });
    this.liveRooms.setParticipants(1, [
      ...this.liveRooms.roomById(1).active_participants,
      {
        id: 2,
        username: "bob",
        avatar_template: "/letter_avatar_proxy/v4/letter/b/{size}.png",
        is_video_on: true,
      },
    ]);
    await settled();

    assert
      .dom(".live-call-widget .live-video-tile[data-user-id='2']")
      .exists("adds a participant tile while the widget is docked");
    assert
      .dom(
        ".live-call-widget .live-video-tile[data-user-id='2'] video.live-video-tile__video"
      )
      .exists("renders the live remote video element in the widget");

    this.liveRooms.setParticipants(1, [
      this.liveRooms.roomById(1).active_participants[0],
    ]);
    await settled();

    assert
      .dom(".live-call-widget .live-video-tile[data-user-id='2']")
      .doesNotExist("removes the participant tile while the widget is docked");

    await clearRender();

    assert.deepEqual(
      this.liveWebrtc.watchingCalls.at(-1),
      { roomId: 1, watching: false, options: { keepVideo: true } },
      "clears the widget watch state when the widget is removed"
    );
  });

  test("hides on the room's own page even when the URL carries extra query params", async function (assert) {
    const router = this.owner.lookup("service:router");

    await render(<template><LiveCallWidget /></template>);
    assert.dom(".live-call-widget").exists("shows while docked elsewhere");

    router.currentRoute = {
      name: "live-room",
      params: { slug: "test-room" },
      queryParams: { chat: "true" },
    };
    await settled();

    assert
      .dom(".live-call-widget")
      .doesNotExist("hides on the room's own page, regardless of query params");

    assert.false(
      this.liveWebrtc.watchingCalls.at(-1).watching,
      "releases the widget lease when returning to the active room page"
    );

    router.currentRoute = { name: "discovery.latest", params: {} };
    await settled();

    assert
      .dom(".live-call-widget")
      .exists("shows again once navigated away from the room page");
  });

  test("stays hidden while the user has hidden the call widget", async function (assert) {
    await render(<template><LiveCallWidget /></template>);
    assert.dom(".live-call-widget").exists("shows by default");

    this.liveWebrtc.callWidgetHidden = true;
    await settled();

    assert
      .dom(".live-call-widget")
      .doesNotExist("hides while the preference is on");

    assert.false(
      this.liveWebrtc.watchingCalls.at(-1).watching,
      "hidden widget does not keep subscribing"
    );

    this.liveWebrtc.callWidgetHidden = false;
    await settled();
    assert.true(
      this.liveWebrtc.watchingCalls.at(-1).watching,
      "showing the widget reacquires its watch"
    );

    assert
      .dom(".live-call-widget")
      .exists("shows again once the preference is turned off");
  });

  test("releases the old room when the active widget room changes", async function (assert) {
    const secondRoom = {
      ...this.liveRooms.rooms[0],
      id: 2,
      slug: "second-room",
    };
    this.liveRooms.rooms = [...this.liveRooms.rooms, secondRoom];
    await render(<template><LiveCallWidget /></template>);

    this.liveWebrtc.activeRoomId = 2;
    await settled();

    assert.deepEqual(
      this.liveWebrtc.watchingCalls.slice(-2),
      [
        { roomId: 1, watching: false, options: { keepVideo: true } },
        { roomId: 2, watching: true, options: {} },
      ],
      "releases the captured old room and acquires the new one"
    );
    assert.dom(".live-call-widget").hasAttribute("data-room-id", "2");
  });

  test("a different room page does not hide or release the active widget", async function (assert) {
    await render(<template><LiveCallWidget /></template>);
    const calls = this.liveWebrtc.watchingCalls.length;
    this.owner.lookup("service:router").currentRoute = {
      name: "live-room",
      params: { slug: "another-room" },
    };
    await settled();

    assert.dom(".live-call-widget").exists();
    assert.strictEqual(this.liveWebrtc.watchingCalls.length, calls);
    assert.true(this.liveWebrtc.watchingCalls.at(-1).watching);
  });

  test("collapses a crowd into a +N overflow tile", async function (assert) {
    // A small persisted size makes the solver's slot count independent of the
    // test viewport.
    this.owner.lookup("service:key-value-store").set({
      key: "voice-widget-size",
      value: JSON.stringify({ width: 320, height: 220 }),
    });

    const fakes = Array.from({ length: 11 }, (_, i) => {
      const letter = String.fromCharCode(97 + i);
      return {
        id: 100 + i,
        username: `user_${letter}`,
        avatar_template: `/letter_avatar_proxy/v4/letter/${letter}/{size}.png`,
      };
    });
    this.liveRooms.setParticipants(1, [
      ...this.liveRooms.roomById(1).active_participants,
      ...fakes,
    ]);

    await render(<template><LiveCallWidget /></template>);
    await waitUntil(() =>
      document.querySelector(".live-call-widget__overflow-tile")
    );

    const tileCount = document.querySelectorAll(
      ".live-call-widget .live-video-tile"
    ).length;
    const hidden = parseInt(
      document
        .querySelector(".live-call-widget__overflow-count")
        .textContent.trim()
        .replace("+", ""),
      10
    );

    assert.true(tileCount < 12, "hides part of the crowd");
    assert.true(hidden >= 2, "the overflow tile absorbs at least two people");
    assert.strictEqual(
      tileCount + hidden,
      12,
      "every participant is either a tile or counted"
    );
    assert
      .dom(".live-call-widget__overflow-avatars img")
      .exists("previews hidden participants' avatars");
  });

  test("keeps camera publishers out of the overflow", async function (assert) {
    this.owner.lookup("service:key-value-store").set({
      key: "voice-widget-size",
      value: JSON.stringify({ width: 320, height: 220 }),
    });

    const fakes = Array.from({ length: 9 }, (_, i) => {
      const letter = String.fromCharCode(97 + i);
      return {
        id: 100 + i,
        username: `user_${letter}`,
        avatar_template: `/letter_avatar_proxy/v4/letter/${letter}/{size}.png`,
      };
    });
    this.liveWebrtc.videoStreams.set("1:300", { id: "zed-video" });
    this.liveRooms.setParticipants(1, [
      ...this.liveRooms.roomById(1).active_participants,
      ...fakes,
      {
        id: 300,
        username: "zed",
        avatar_template: "/letter_avatar_proxy/v4/letter/z/{size}.png",
        is_video_on: true,
      },
    ]);

    await render(<template><LiveCallWidget /></template>);
    await waitUntil(() =>
      document.querySelector(".live-call-widget__overflow-tile")
    );

    assert
      .dom(
        ".live-call-widget .live-video-tile[data-user-id='300'] video.live-video-tile__video"
      )
      .exists("the camera publisher is promoted out of the overflow tail");
    assert
      .dom(".live-call-widget .live-video-tile[data-user-id='100']")
      .doesNotExist("an avatar-only participant yields the slot");
  });

  test("shows everyone without an overflow tile when they fit", async function (assert) {
    const fakes = Array.from({ length: 3 }, (_, i) => {
      const letter = String.fromCharCode(97 + i);
      return {
        id: 100 + i,
        username: `user_${letter}`,
        avatar_template: `/letter_avatar_proxy/v4/letter/${letter}/{size}.png`,
      };
    });
    this.liveRooms.setParticipants(1, [
      ...this.liveRooms.roomById(1).active_participants,
      ...fakes,
    ]);

    await render(<template><LiveCallWidget /></template>);
    await waitUntil(
      () =>
        document.querySelectorAll(".live-call-widget .live-video-tile")
          .length === 4
    );

    assert
      .dom(".live-call-widget .live-video-tile")
      .exists({ count: 4 }, "renders a tile per participant");
    assert
      .dom(".live-call-widget__overflow-tile")
      .doesNotExist("no overflow tile when everyone fits");
  });

  test("resizing below the widget threshold enters extra minimized mode", async function (assert) {
    await render(<template><LiveCallWidget /></template>);

    const widget = document.querySelector(".live-call-widget");
    widget.getBoundingClientRect = () => ({
      left: 100,
      top: 100,
      right: 500,
      bottom: 340,
      width: 400,
      height: 240,
    });

    await triggerEvent(".live-call-widget__resize.--se", "mousedown", {
      button: 0,
      clientX: 500,
      clientY: 340,
    });
    await triggerEvent(window, "mousemove", {
      clientX: 250,
      clientY: 220,
    });
    await triggerEvent(window, "mouseup");

    assert
      .dom(".live-call-widget")
      .hasClass(
        "--extra-minimized",
        "marks the widget as extra minimized after crossing the resize threshold"
      );
    assert
      .dom(".live-call-widget__tiles")
      .doesNotExist("hides participant tiles in extra minimized mode");
    assert
      .dom(".live-call-widget__controls button")
      .exists({ count: 2 }, "only renders expand and leave controls");
    assert.false(
      /inset-inline-start|inset-block-start/.test(
        document.querySelector(".live-call-widget").getAttribute("style") ?? ""
      ),
      "keeps the extra minimized widget pinned to the bottom-right corner"
    );

    assert.false(
      this.liveWebrtc.watchingCalls.at(-1).watching,
      "extra minimized widget has no video tiles and releases its watch"
    );

    await click(".live-call-widget__expand");

    assert.true(
      this.liveWebrtc.watchingCalls.at(-1).watching,
      "expanding reacquires video watching"
    );

    assert
      .dom(".live-call-widget")
      .doesNotHaveClass(
        "--extra-minimized",
        "expands back to the default widget dimensions"
      );
    assert
      .dom(".live-call-widget__tiles")
      .exists("restores the default widget content");
    assert.false(
      /inset-inline-start|inset-block-start/.test(
        document.querySelector(".live-call-widget").getAttribute("style") ?? ""
      ),
      "expands from the bottom-right corner instead of the old resize position"
    );
  });

  test("announces the mute shortcut on the mic button when available", async function (assert) {
    const shortcut = formatShortcut("mod+d");
    const micButton =
      ".live-call-controls__mic-combo .live-call-controls__combo-main";

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(micButton)
      .hasAttribute(
        "aria-keyshortcuts",
        shortcut.aria,
        "sets aria-keyshortcuts when unmuted"
      )
      .hasAttribute(
        "title",
        `${i18n("live.room.mic_on")} (${shortcut.label})`,
        "includes the mute shortcut in the unmuted title"
      );

    this.liveWebrtc.audioEnabled = false;
    await settled();

    assert
      .dom(micButton)
      .hasAttribute(
        "title",
        `${i18n("live.room.mic_off")} (${shortcut.label})`,
        "includes the mute shortcut in the muted title"
      );

    this.liveWebrtc.pttEnabled = true;
    await settled();

    assert
      .dom(micButton)
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "drops aria-keyshortcuts while Push to Talk controls the mic"
      )
      .hasAttribute(
        "title",
        i18n("live.ptt.controlled_by_ptt"),
        "shows the PTT title while Push to Talk is enabled"
      );

    this.liveWebrtc.pttEnabled = false;
    this.liveWebrtc.audioEnabled = true;
    sinon.stub(capabilities, "hasKeyboard").get(() => false);

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(micButton)
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "drops aria-keyshortcuts when no physical keyboard is present"
      )
      .hasAttribute(
        "title",
        i18n("live.room.mic_on"),
        "drops the shortcut hint from the title without a keyboard"
      );
  });

  test("announces the camera shortcut on the camera button when available", async function (assert) {
    const shortcut = formatShortcut("mod+e");
    const cameraButtonSelector = () =>
      `.live-call-controls__combo button[aria-label="${
        this.liveWebrtc.localVideoKind === "camera"
          ? i18n("live.video.camera_off")
          : i18n("live.video.camera_on")
      }"]`;

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(cameraButtonSelector())
      .hasAttribute(
        "aria-label",
        i18n("live.video.camera_on"),
        "keeps aria-label free of the shortcut text when off"
      )
      .hasAttribute(
        "aria-keyshortcuts",
        shortcut.aria,
        "sets aria-keyshortcuts when camera can be enabled"
      )
      .hasAttribute(
        "title",
        `${i18n("live.video.camera_on")} (${shortcut.label})`,
        "includes the camera shortcut in the title when off"
      );

    this.liveWebrtc.localVideoKind = "camera";
    await settled();

    assert
      .dom(cameraButtonSelector())
      .hasAttribute(
        "aria-label",
        i18n("live.video.camera_off"),
        "updates aria-label cleanly when camera is active"
      )
      .hasAttribute(
        "title",
        `${i18n("live.video.camera_off")} (${shortcut.label})`,
        "includes the camera shortcut in the title when active"
      );

    this.liveWebrtc.localVideoKind = null;
    this.liveWebrtc.cameraPermissionGranted = false;
    await settled();

    assert
      .dom(cameraButtonSelector())
      .doesNotHaveAttribute(
        "disabled",
        "keeps the camera button clickable so first-time users can grant permission"
      )
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "drops aria-keyshortcuts without browser camera permission"
      )
      .hasAttribute(
        "title",
        i18n("live.video.camera_on"),
        "drops the shortcut hint from the title without browser camera permission"
      );

    this.liveWebrtc.localVideoKind = "camera";
    await settled();

    assert
      .dom(cameraButtonSelector())
      .hasAttribute(
        "aria-keyshortcuts",
        shortcut.aria,
        "keeps aria-keyshortcuts when camera is active even without browser permission"
      )
      .hasAttribute(
        "title",
        `${i18n("live.video.camera_off")} (${shortcut.label})`,
        "keeps the shortcut hint when camera is active"
      );

    this.liveWebrtc.cameraPermissionGranted = true;
    this.liveWebrtc.localVideoKind = null;
    this.liveWebrtc.canPublishCamera = () => false;

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(cameraButtonSelector())
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "drops aria-keyshortcuts when camera publishing is disabled"
      )
      .hasAttribute(
        "title",
        i18n("live.video.camera_on"),
        "drops the shortcut hint from the title when camera is disabled"
      );

    this.liveWebrtc.canPublishCamera = () => true;
    sinon.stub(capabilities, "hasKeyboard").get(() => false);

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(cameraButtonSelector())
      .doesNotHaveAttribute(
        "aria-keyshortcuts",
        "drops aria-keyshortcuts when no physical keyboard is present"
      )
      .hasAttribute(
        "title",
        i18n("live.video.camera_on"),
        "drops the shortcut hint from the title without a keyboard"
      );
  });

  test("renders compact captions capped at two lines when subtitles are enabled", async function (assert) {
    this.liveWebrtc.subtitlesAvailable = true;
    this.liveWebrtc.subtitlesEnabled = true;
    const now = Date.now();
    this.liveWebrtc.captions = [
      { id: 1, roomId: 1, username: "alice", text: "First line", at: now },
      { id: 2, roomId: 1, username: "bob", text: "Second line", at: now },
      { id: 3, roomId: 1, username: "carol", text: "Third line", at: now },
    ];

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(".live-call-widget .live-captions.--compact")
      .exists("renders the compact caption overlay inside the widget");
    assert
      .dom(".live-call-widget .live-captions__line")
      .exists({ count: 2 }, "caps widget captions at two visible lines");
    assert
      .dom(".live-call-widget .live-captions")
      .doesNotIncludeText("First line", "drops the oldest line")
      .includesText("Second line")
      .includesText("Third line");
  });

  test("renders both screen and camera tiles for a participant sharing both in the widget", async function (assert) {
    const camStream = { id: "bob-cam", getVideoTracks: () => [{ id: "c1" }] };
    const screenStream = {
      id: "bob-screen",
      getVideoTracks: () => [{ id: "s1" }],
    };
    this.liveWebrtc.videoStreams.set("1:2", camStream);
    this.liveWebrtc.remoteScreenStreamFor = (_roomId, userId) =>
      userId === 2 ? screenStream : null;

    this.liveRooms.setParticipants(1, [
      ...this.liveRooms.roomById(1).active_participants,
      {
        id: 2,
        username: "bob",
        avatar_template: "/letter_avatar_proxy/v4/letter/b/{size}.png",
        is_video_on: true,
        is_screen_sharing: true,
      },
    ]);

    await render(<template><LiveCallWidget /></template>);

    assert
      .dom(
        ".live-call-widget .live-video-tile.--video[data-user-id='2'][data-tile-kind='screen']"
      )
      .exists("renders bob's screen tile in the widget");
    assert
      .dom(
        ".live-call-widget .live-video-tile.--video[data-user-id='2'][data-tile-kind='camera']"
      )
      .exists("renders bob's camera tile alongside his screen share");
    assert
      .dom(".live-call-widget__overflow-tile")
      .doesNotExist("does not count bob as hidden");
  });
});
