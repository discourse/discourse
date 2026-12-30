import { tracked } from "@glimmer/tracking";
import Service from "@ember/service";
import { click, render, settled } from "@ember/test-helpers";
import { module, test } from "qunit";
import sinon from "sinon";
import DMenus from "discourse/float-kit/components/d-menus";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import dSelect from "discourse/tests/helpers/ui-kit/select/d-select-helper";
import { i18n } from "discourse-i18n";
import LiveRoomPage from "discourse/plugins/live/discourse/components/live/room-page";
import LiveCaptionSettingsModal from "discourse/plugins/live/discourse/components/modal/live-caption-settings";

class LiveRoomsStub extends Service {
  @tracked rooms = [];

  roomById(id) {
    return this.rooms.find((room) => Number(room.id) === Number(id));
  }

  isParticipantSpeaking() {
    return false;
  }
}

class LiveWebrtcStub extends Service {
  @tracked activeRoomId = 1;
  @tracked audioEnabled = true;
  @tracked deafened = false;
  @tracked keepCameraWhileScreenSharing = true;
  @tracked localVideoKind = null;
  @tracked pttEnabled = false;
  @tracked subtitlesAvailable = false;
  @tracked subtitlesEnabled = false;
  @tracked transcribingRoomId = null;
  @tracked transcriptEntries = [];
  @tracked transcriptEntriesRoomId = null;

  @tracked inputDeviceId = "system_default";
  @tracked noiseSuppressionMode = "none";
  @tracked noiseSuppressionState = "off";
  outputDeviceId = "system_default";
  screenShareSupported = true;
  videoInputDeviceId = "system_default";
  watchingCalls = [];
  inputDevicePicks = [];
  noiseSuppressionPicks = [];

  get activeRoom() {
    return this.liveRooms.roomById(this.activeRoomId);
  }

  setNoiseSuppressionMode(mode) {
    this.noiseSuppressionPicks.push(mode);
    this.noiseSuppressionMode = mode;
  }

  async setInputDevice(deviceId) {
    this.inputDevicePicks.push(deviceId);
    this.inputDeviceId = deviceId;
  }

  connectionStateFor() {
    return "connected";
  }

  canDiagnoseConnection() {
    return false;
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

  isActiveRoom() {
    return false;
  }

  isTranscribingRoom(roomId) {
    return (
      this.transcribingRoomId !== null &&
      Number(this.transcribingRoomId) === Number(roomId)
    );
  }

  isRecordingLocally() {
    return false;
  }

  acquireVideoWatch(roomId) {
    this.watchingCalls.push({ roomId, watching: true });
    return () => this.watchingCalls.push({ roomId, watching: false });
  }

  join() {}
  leave() {}
  acceptSpeakInvitation() {
    this.acceptedInviteRoomIds = [
      ...(this.acceptedInviteRoomIds || []),
      ...arguments,
    ];
  }

  declineSpeakInvitation() {
    this.declinedInviteRoomIds = [
      ...(this.declinedInviteRoomIds || []),
      ...arguments,
    ];
  }

  stepDownFromStage() {
    this.steppedDownRoomIds = [
      ...(this.steppedDownRoomIds || []),
      ...arguments,
    ];
  }

  captionsFor() {
    return [];
  }

  toggleMute() {}
  toggleDeafen() {}
  toggleCamera() {}
  toggleScreenShare() {}
  toggleKeepCameraWhileScreenSharing() {
    this.keepCameraWhileScreenSharing = !this.keepCameraWhileScreenSharing;
  }

  toggleSubtitles() {
    this.subtitlesEnabled = !this.subtitlesEnabled;
  }

  toggleTranscriptRecording(roomId) {
    this.toggledTranscriptRoomIds = [
      ...(this.toggledTranscriptRoomIds || []),
      roomId,
    ];
    this.transcribingRoomId = this.isTranscribingRoom(roomId) ? null : roomId;
  }

  openTranscriptDraft() {
    this.openedTranscriptDraftCount =
      (this.openedTranscriptDraftCount || 0) + 1;
  }

  attachVideoStream() {}
  getParticipantVolume() {
    return 1;
  }

  isParticipantMuted() {
    return false;
  }

  remoteStreamFor() {
    return { id: "stream" };
  }
}

class RouterStub extends Service {
  transitionTo() {}
}

class ModalStub extends Service {
  show() {}
}

class CapabilitiesStub extends Service {
  viewport = { md: true };
  touch = false;
}

async function selectParticipantFromOpenMenu(owner) {
  const menuService = owner.lookup("service:menu");
  const menu = menuService.getByIdentifier("live-participant-menu");
  menu.options.data.onSpotlight(menu.options.data.participant.id);
  await menuService.close(menu);
}

async function selectLayout(owner, layout) {
  await click(".live-room-menu-trigger");
  await click(".live-room-page__layout-trigger");
  owner
    .lookup("service:menu")
    .getByIdentifier("live-call-submenu")
    .options.data.onSelect(layout);
  await settled();
}

module("Integration | Component | Live | RoomPage", function (hooks) {
  setupRenderingTest(hooks);

  hooks.beforeEach(function () {
    this.currentUser = logIn(this.owner);

    this.owner.unregister("service:capabilities");
    this.owner.register("service:capabilities", CapabilitiesStub);
    this.owner.unregister("service:live-rooms");
    this.owner.register("service:live-rooms", LiveRoomsStub);
    this.owner.unregister("service:live-webrtc");
    this.owner.register("service:live-webrtc", LiveWebrtcStub);
    this.owner.unregister("service:router");
    this.owner.register("service:router", RouterStub);
    this.owner.unregister("service:modal");
    this.owner.register("service:modal", ModalStub);

    this.liveRooms = this.owner.lookup("service:live-rooms");
    this.liveWebrtc = this.owner.lookup("service:live-webrtc");
    this.liveWebrtc.liveRooms = this.liveRooms;

    this.room = {
      id: 1,
      slug: "test-room",
      name: "Test Room",
      chat_available: true,
      video_enabled: true,
      description_excerpt: "Room description",
      active_participants: [
        {
          id: this.currentUser.id,
          username: this.currentUser.username,
          avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
        },
        {
          id: 2,
          username: "bob",
          avatar_template: "/letter_avatar_proxy/v4/letter/b/{size}.png",
          is_video_on: true,
        },
        {
          id: 3,
          username: "cara",
          avatar_template: "/letter_avatar_proxy/v4/letter/c/{size}.png",
          is_video_on: true,
        },
      ],
    };

    this.liveRooms.rooms = [this.room];

    // Publishes a roster change the way the room service does, with a new
    // room object, so tracked getters see it.
    this.updateParticipant = (id, changes) => {
      this.room = {
        ...this.room,
        active_participants: this.room.active_participants.map((participant) =>
          participant.id === id ? { ...participant, ...changes } : participant
        ),
      };
      this.liveRooms.rooms = [this.room];
    };
  });

  test("room page watch follows room changes and teardown", async function (assert) {
    const showPage = tracked(true);
    const room = tracked(this.room);
    await render(
      <template>
        {{#if showPage.value}}
          <LiveRoomPage @room={{room.value}} />
        {{/if}}
      </template>
    );
    assert.deepEqual(this.liveWebrtc.watchingCalls, [
      { roomId: 1, watching: true },
    ]);

    room.value = { ...this.room, id: 2, slug: "second-room" };
    this.liveRooms.rooms = [room.value];
    await settled();
    assert.deepEqual(
      this.liveWebrtc.watchingCalls[1],
      { roomId: 1, watching: false },
      "releases the captured original room"
    );
    assert.deepEqual(
      this.liveWebrtc.watchingCalls.at(-1),
      { roomId: 2, watching: true },
      "watches the replacement room"
    );

    showPage.value = false;
    await settled();
    assert.deepEqual(this.liveWebrtc.watchingCalls.at(-1), {
      roomId: 2,
      watching: false,
    });
  });

  test("defaults to the tiled layout with the layout switcher available", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page")
      .hasClass("--tiled", "defaults to tiled layout");
    assert.dom(".live-room-page__grid").exists("renders the tiled grid");

    // The layout switcher lives behind the overflow menu. Switching layouts
    // through the nested `menu`-service submenu needs the app's modal/portal
    // outlets, so the end-to-end switch is covered by a system spec.
    await click(".live-room-menu-trigger");
    assert
      .dom(".live-room-page__layout-trigger")
      .exists("exposes the layout switcher in the overflow menu");
  });

  test("a one-to-one call floats the self view over the other participant", async function (assert) {
    this.room.active_participants = this.room.active_participants.slice(0, 2);

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        `.live-room-page__grid > .live-room-page__pip[data-user-id='${this.currentUser.id}']`
      )
      .exists("renders the current user as the floating self view");
    assert
      .dom(".live-room-page__tiles .live-video-tile")
      .exists({ count: 1 }, "leaves only the other participant in the grid");
    assert
      .dom(".live-room-page__tiles .live-video-tile[data-user-id='2']")
      .exists("the other participant gets the stage");
  });

  test("calls with more than two participants keep everyone in the grid", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert.dom(".live-room-page__pip").doesNotExist("no floating self view");
    assert
      .dom(".live-room-page__tiles .live-video-tile")
      .exists({ count: 3 }, "every participant is tiled");
  });

  test("a stage room defaults to the presentation layout", async function (assert) {
    this.room.room_type = "stage";
    // Keep the chat panel out of this test; the chat-open default is covered
    // separately.
    this.room.chat_available = false;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "stage rooms default to presentation");
    assert
      .dom(".live-room-page")
      .doesNotHaveClass("--tiled", "the tiled default no longer applies");
    assert
      .dom(".live-room-page__presentation")
      .exists("renders the featured-presenter layout");
  });

  test("presentation layout automatically features the first screen share", async function (assert) {
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants[2].is_screen_sharing = true;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("automatically features the first screen share");
    assert
      .dom(
        ".live-room-page__presentation-rail .live-video-tile[data-user-id='3']"
      )
      .exists("keeps the other screen share in the rail");
  });

  test("a reconnecting sharer whose video isn't arriving doesn't take the presentation", async function (assert) {
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants[1].reconnecting = true;
    this.room.active_participants[2].is_screen_sharing = true;
    this.owner.lookup("service:live-webrtc").remoteStreamFor = () => ({
      getVideoTracks: () => [],
    });

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='3']"
      )
      .exists("features the share that is actually arriving");
  });

  test("spotlights a selected participant for the viewer", async function (assert) {
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants[2].is_screen_sharing = true;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    await click(".live-video-tile[data-user-id='3'] .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "switches to presentation layout");
    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='3']"
      )
      .exists("features the selected screen share");

    await click(".live-room-page__presentation-main .live-video-tile__menu");
    const participantMenu = this.owner
      .lookup("service:menu")
      .getByIdentifier("live-participant-menu");
    assert.true(
      participantMenu.options.data.isSpotlighted,
      "marks the spotlight as active"
    );
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("returns to automatic screen-share selection");
  });

  test("the normal presentation layout control restores automatic selection", async function (assert) {
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants[2].is_screen_sharing = true;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    await click(".live-video-tile[data-user-id='3'] .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();
    await selectLayout(this.owner, "presentation");

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("the default control restores automatic selection");
  });

  test("a spotlighted publisher receives the mobile video budget", async function (assert) {
    this.owner.lookup("service:capabilities").viewport.md = false;
    this.room.active_participants.push(
      ...[4, 5, 6].map((id) => ({
        id,
        username: `user${id}`,
        avatar_template: `/letter_avatar_proxy/v4/letter/u/{size}.png`,
        is_video_on: true,
      }))
    );

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-video-tile[data-user-id='6']")
      .hasClass("--avatar", "the last publisher starts outside the budget");

    await click(".live-video-tile[data-user-id='6'] .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='6']"
      )
      .hasClass("--video", "the spotlighted publisher receives live video");
  });

  test("falls back when the spotlighted participant leaves", async function (assert) {
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants[2].is_screen_sharing = true;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);
    await click(".live-video-tile[data-user-id='3'] .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    this.liveRooms.rooms = [
      {
        ...this.room,
        active_participants: this.room.active_participants.filter(
          (participant) => participant.id !== 3
        ),
      },
    ];
    await settled();

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("falls back to automatic selection");

    this.liveRooms.rooms = [this.room];
    await settled();

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("does not restore a stale spotlight if the participant rejoins");
  });

  test("auto layout features another participant's screen share while it lasts", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert.dom(".live-room-page").hasClass("--tiled", "starts tiled");

    this.updateParticipant(2, { is_screen_sharing: true });
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "switches to presentation for the share");
    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2']"
      )
      .exists("features the participant who is sharing");

    this.updateParticipant(2, { is_screen_sharing: false });
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--tiled", "returns to tiles when the share stops");
  });

  test("auto layout ignores the viewer's own screen share", async function (assert) {
    this.liveWebrtc.localVideoKind = "screen";
    this.updateParticipant(this.currentUser.id, { is_screen_sharing: true });

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page")
      .hasClass("--tiled", "keeps the presenter looking at the room");
  });

  test("auto layout features another share over the viewer's own", async function (assert) {
    this.liveWebrtc.localVideoKind = "screen";
    this.updateParticipant(this.currentUser.id, { is_screen_sharing: true });
    this.updateParticipant(3, { is_screen_sharing: true });

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='3']"
      )
      .exists("features the other participant's share");
  });

  test("a fixed layout choice is not overridden by a screen share", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);
    await selectLayout(this.owner, "tiled");

    this.updateParticipant(2, { is_screen_sharing: true });
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--tiled", "keeps the layout the viewer picked");

    await selectLayout(this.owner, "auto");

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "choosing auto again follows the share");
  });

  test("auto layout waits for a fullscreen tile to exit before switching", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    const tile = document.querySelector(".live-video-tile[data-user-id='3']");
    Object.defineProperty(document, "fullscreenElement", {
      configurable: true,
      get: () => tile,
    });

    try {
      document.dispatchEvent(new Event("fullscreenchange"));
      this.updateParticipant(2, { is_screen_sharing: true });
      await settled();

      assert
        .dom(".live-room-page")
        .hasClass("--tiled", "keeps the fullscreen tile mounted");
    } finally {
      delete document.fullscreenElement;
    }

    document.dispatchEvent(new Event("fullscreenchange"));
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "switches once fullscreen ends");
  });

  test("unpinning in auto layout returns to tiles when nobody is sharing", async function (assert) {
    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    await click(".live-video-tile[data-user-id='3'] .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "pinning features the participant");

    await click(".live-room-page__presentation-main .live-video-tile__menu");
    await selectParticipantFromOpenMenu(this.owner);
    await settled();

    assert
      .dom(".live-room-page")
      .hasClass("--tiled", "unpinning returns to tiles");
  });

  test("a featured screen share receives the mobile video budget", async function (assert) {
    this.owner.lookup("service:capabilities").viewport.md = false;
    this.room.active_participants.push(
      ...[4, 5, 6].map((id) => ({
        id,
        username: `user${id}`,
        avatar_template: `/letter_avatar_proxy/v4/letter/u/{size}.png`,
        is_video_on: true,
      })),
      {
        id: 7,
        username: "presenter",
        avatar_template: `/letter_avatar_proxy/v4/letter/p/{size}.png`,
        is_screen_sharing: true,
      }
    );

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='7']"
      )
      .hasClass("--video", "the share is live video, not an avatar");
  });

  test("a joined stage room with chat available opens the chat panel by default", async function (assert) {
    // The panel prepares its chat session on mount; an empty payload keeps it
    // in the pre-thread composer state without touching chat internals.
    pretender.post("/live/rooms/1/chat_session", () => response({}));

    this.room.room_type = "stage";

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page")
      .hasClass("--chat-open", "the chat panel is open by default");
    assert.dom(".live-chat").exists("mounts the chat panel");
  });

  test("stage rooms separate speakers on stage from listeners in the audience with raised hands first", async function (assert) {
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.active_participants = [
      {
        id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
        role: "participant",
      },
      {
        id: 2,
        username: "host",
        avatar_template: "/letter_avatar_proxy/v4/letter/h/{size}.png",
        role: "moderator",
      },
      {
        id: 3,
        username: "panelist",
        avatar_template: "/letter_avatar_proxy/v4/letter/p/{size}.png",
        role: "speaker",
      },
      {
        id: 4,
        username: "zoe",
        avatar_template: "/letter_avatar_proxy/v4/letter/z/{size}.png",
        role: "participant",
        hand_raised_at: 100,
      },
    ];
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page__presentation .live-video-tile")
      .exists(
        { count: 2 },
        "only moderators and speakers render as stage tiles"
      );
    assert
      .dom(
        ".live-video-tile[data-user-id='2'] .live-video-tile__role.--moderator"
      )
      .exists("renders moderator role badge on stage tile");
    assert
      .dom(
        ".live-video-tile[data-user-id='3'] .live-video-tile__role.--speaker"
      )
      .exists("renders speaker role badge on stage tile");

    assert
      .dom(".live-room-page__audience-member")
      .exists({ count: 2 }, "renders listeners in the audience section");
    assert
      .dom(".live-room-page__audience-member:first-child")
      .hasAttribute(
        "data-user-id",
        "4",
        "pins raised-hand listener to the front of the audience"
      );

    assert
      .dom(".live-call-controls__mic-combo")
      .doesNotExist("hides the microphone toggle for stage listeners");
    assert
      .dom(".live-call-controls__raise-hand")
      .exists("shows raise hand for stage listeners");
  });

  test("stage invitation banner lets an invited listener join the stage or decline", async function (assert) {
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.active_participants = [
      {
        id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
        role: "participant",
        speak_invited_at: 123,
        speak_invited_by: "host",
      },
      {
        id: 2,
        username: "host",
        avatar_template: "/letter_avatar_proxy/v4/letter/h/{size}.png",
        role: "moderator",
      },
    ];
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page__stage-invite")
      .exists("renders the invitation banner for the invited listener");

    await click(".live-room-page__stage-invite-accept");
    assert.deepEqual(this.liveWebrtc.acceptedInviteRoomIds, [1]);

    await click(".live-room-page__stage-invite-decline");
    assert.deepEqual(this.liveWebrtc.declinedInviteRoomIds, [1]);
  });

  test("stage speakers see the step-down control and can move back to audience", async function (assert) {
    this.currentUser.set("admin", false);
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.creator_id = 2;
    this.room.active_participants = [
      {
        id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
        role: "speaker",
      },
      {
        id: 2,
        username: "host",
        avatar_template: "/letter_avatar_proxy/v4/letter/h/{size}.png",
        role: "moderator",
      },
    ];
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-call-controls__step-down")
      .exists("renders Move to audience control for stage speakers");
    await click(".live-call-controls__step-down");
    assert.deepEqual(this.liveWebrtc.steppedDownRoomIds, [1]);
  });

  test("the open device submenu follows devices plugged in after it opened", async function (assert) {
    let devices = [
      { kind: "audioinput", deviceId: "desk-mic", label: "Desk mic" },
    ];
    sinon
      .stub(navigator.mediaDevices, "enumerateDevices")
      .callsFake(async () => devices);
    const submenuRows = () =>
      [
        ...document.querySelectorAll(
          "[data-content][data-identifier='live-call-submenu'] .btn"
        ),
      ].map((row) => row.textContent.trim());
    const systemDefault = i18n("live.devices.system_default");
    // On a desktop viewport the submenu floats beside the menu; a mobile one
    // would draw it as a modal.
    this.owner.lookup("service:capabilities").viewport = { sm: true, md: true };

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );
    await click(
      ".live-call-controls__mic-combo .live-call-controls__combo-caret"
    );
    await click(".live-call-menu__device-row");

    assert.deepEqual(
      submenuRows(),
      [systemDefault, "Desk mic"],
      "the submenu lists the microphones known when it opened"
    );

    devices = [
      ...devices,
      { kind: "audioinput", deviceId: "headset", label: "Headset" },
    ];
    navigator.mediaDevices.dispatchEvent(new Event("devicechange"));
    await settled();

    assert.deepEqual(
      submenuRows(),
      [systemDefault, "Desk mic", "Headset"],
      "a microphone plugged in while it is open joins the list"
    );
  });

  test("picks a microphone from the audio menu", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:capabilities").viewport = { sm: true, md: true };
    this.liveWebrtc.inputDeviceId = "desk-mic";
    sinon.stub(navigator.mediaDevices, "enumerateDevices").resolves([
      { kind: "audioinput", deviceId: "desk-mic", label: "Desk mic" },
      { kind: "audioinput", deviceId: "headset", label: "Headset" },
    ]);
    const field = ".live-call-menu__input-select";

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );
    await click(
      ".live-call-controls__mic-combo .live-call-controls__combo-caret"
    );

    assert
      .dSelect(field)
      .hasCaption(
        i18n("live.voice_settings.input_audio"),
        "the select's caption names the field"
      );
    assert
      .dSelect(field)
      .hasIcon("microphone", "the select carries the row's icon");
    assert.dSelect(field).hasName("Desk mic", "it names the held microphone");

    await dSelect(field).select("headset");

    assert.deepEqual(
      this.liveWebrtc.inputDevicePicks,
      ["headset"],
      "the picked microphone is handed to the call"
    );
  });

  test("only one of the audio menu's lists is open at a time", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    this.owner.lookup("service:capabilities").viewport = { sm: true, md: true };
    sinon
      .stub(navigator.mediaDevices, "enumerateDevices")
      .resolves([
        { kind: "audioinput", deviceId: "desk-mic", label: "Desk mic" },
      ]);
    const devices = ".live-call-menu__input-select";
    const modes = ".live-call-menu__noise-suppression-select";

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );
    await click(
      ".live-call-controls__mic-combo .live-call-controls__combo-caret"
    );
    await dSelect(devices).open();
    await dSelect(modes).open();

    assert.dSelect(modes).isOpen("the noise suppression list opens");
    assert.dSelect(devices).isClosed("the device list closes");

    await dSelect(devices).open();

    assert.dSelect(modes).isClosed("opening the device list closes it again");
  });

  test("picks the noise suppression mode from the audio menu", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    sinon.stub(navigator.mediaDevices, "enumerateDevices").resolves([]);
    const field = ".live-call-menu__noise-suppression-select";

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );
    await click(
      ".live-call-controls__mic-combo .live-call-controls__combo-caret"
    );

    assert
      .dSelect(field)
      .hasCaption(
        i18n("live.voice_settings.noise_suppression"),
        "the select's caption names the field"
      );
    assert
      .dSelect(field)
      .hasName(
        i18n("live.voice_settings.noise_suppression_modes.none"),
        "it names the current mode"
      );

    await dSelect(field).open();

    assert.strictEqual(
      dSelect(field).option("ai:rnnoise")?.label,
      i18n("live.voice_settings.noise_suppression_ai_modes.ai_rnnoise.name"),
      "an AI mode is named by its engine"
    );
    assert
      .dSelect(field)
      .hasOptionDescription(
        "ai:rnnoise",
        i18n(
          "live.voice_settings.noise_suppression_ai_modes.ai_rnnoise.description"
        ),
        "and describes its trade-off"
      );

    await dSelect(field).select("standard");

    assert.deepEqual(
      this.liveWebrtc.noiseSuppressionPicks,
      ["standard"],
      "the picked mode is handed to the call"
    );
  });

  test("locks the noise suppression mode while it starts", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    sinon.stub(navigator.mediaDevices, "enumerateDevices").resolves([]);
    this.liveWebrtc.noiseSuppressionState = "starting";

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );
    await click(
      ".live-call-controls__mic-combo .live-call-controls__combo-caret"
    );

    assert
      .dSelect(".live-call-menu__noise-suppression-select")
      .isDisabled("the mode can't change until the current one has started");
  });

  test("picks the layout from the room menu", async function (assert) {
    this.siteSettings.enable_new_select_controls = true;
    const field = ".live-room-page__layout-select";

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);
    await click(".live-room-menu-trigger");

    assert
      .dSelect(field)
      .hasCaption(
        i18n("live.room.layout"),
        "the select's caption names the field"
      );
    assert
      .dSelect(field)
      .hasName(i18n("live.video.layout_auto"), "it names the current layout");

    await dSelect(field).select("presentation");

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "the picked layout is shown");
  });

  test("presentation layout omits the rail modifier for a lone participant", async function (assert) {
    this.room.room_type = "stage";
    this.room.chat_available = false;
    this.room.active_participants = [
      {
        id: this.currentUser.id,
        username: this.currentUser.username,
        avatar_template: "/letter_avatar_proxy/v4/letter/a/{size}.png",
        role: "moderator",
      },
    ];
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page__presentation-layout")
      .doesNotHaveClass(
        "--has-rail",
        "a lone presenter takes the full presentation stage"
      );
    assert
      .dom(".live-room-page__presentation-rail")
      .doesNotExist("does not render an empty rail");
  });

  test("presentation layout adapts rail placement to the stage aspect ratio", async function (assert) {
    this.room.chat_available = false;
    this.room.active_participants[1].is_screen_sharing = true;
    this.room.active_participants.push(
      ...[4, 5].map((id) => ({
        id,
        username: `user${id}`,
        avatar_template: "/letter_avatar_proxy/v4/letter/u/{size}.png",
      }))
    );
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    const presentation = document.querySelector(
      ".live-room-page__presentation"
    );
    const main = document.querySelector(".live-room-page__presentation-main");
    const rail = document.querySelector(".live-room-page__presentation-rail");

    assert
      .dom(".live-room-page__presentation-layout")
      .hasClass("--has-rail", "marks the presentation layout as having a rail");

    const setStageSize = (width, height) => {
      presentation.style.flex = "none";
      presentation.style.width = `${width}px`;
      presentation.style.height = `${height}px`;
      // Force layout reflow so container queries recompute synchronously.
      presentation.getBoundingClientRect();
    };

    // Wide landscape (>= 16:10): rail stays on the right side.
    setStageSize(1000, 500);
    let mainRect = main.getBoundingClientRect();
    let railRect = rail.getBoundingClientRect();
    assert.true(
      railRect.left >= mainRect.right - 1,
      "places the rail to the right on wide landscape stages"
    );

    // Near-square / moderate (< 16:10, >= 0.85): rail moves below as one row.
    setStageSize(640, 560);
    mainRect = main.getBoundingClientRect();
    railRect = rail.getBoundingClientRect();
    let tileRects = [...rail.querySelectorAll(".live-video-tile")].map((tile) =>
      tile.getBoundingClientRect()
    );
    assert.true(
      railRect.top >= mainRect.bottom - 1,
      "moves the rail below the spotlight when stage aspect drops below 16:10"
    );
    assert.true(
      tileRects.every((rect) => Math.abs(rect.top - tileRects[0].top) < 2),
      "keeps rail participants in a single horizontal row on near-square stages"
    );
    assert.true(
      tileRects.every((rect) => rect.width / rect.height <= 16 / 9 + 0.05),
      "caps bottom-row tile aspect at 16:9 to avoid cropping faces"
    );

    // Tall portrait (< 0.85): spotlight hugs its aspect and rail wraps 2x2.
    setStageSize(440, 760);
    let presRect = presentation.getBoundingClientRect();
    mainRect = main.getBoundingClientRect();
    railRect = rail.getBoundingClientRect();
    tileRects = [...rail.querySelectorAll(".live-video-tile")].map((tile) =>
      tile.getBoundingClientRect()
    );
    assert.true(
      railRect.top >= mainRect.bottom - 1,
      "keeps the rail below the spotlight on tall portrait stages"
    );
    assert.true(
      mainRect.height / presRect.width <= 9 / 16 + 0.05,
      "hugs the 16:9 spotlight height instead of filling the stage with letterbox void"
    );
    assert.true(
      Math.abs(tileRects[0].top - tileRects[1].top) < 2,
      "places the first two rail participants on the first portrait row"
    );
    assert.true(
      tileRects[2].top >= tileRects[0].bottom - 1,
      "wraps the third rail participant onto a second portrait row"
    );
    assert.true(
      Math.abs(tileRects[2].top - tileRects[3].top) < 2,
      "places the third and fourth rail participants on the second portrait row"
    );
    assert.true(
      rail.scrollWidth <= rail.clientWidth + 1,
      "fits the 2x2 portrait grid without horizontal scrolling"
    );

    // A portrait spotlight feed (9:16) is capped so the rail stays visible.
    const mainTile = main.querySelector(".live-video-tile");
    mainTile.style.aspectRatio = "9 / 16";
    presRect = presentation.getBoundingClientRect();
    mainRect = main.getBoundingClientRect();
    railRect = rail.getBoundingClientRect();
    assert.true(
      mainRect.height / presRect.height <= 0.63,
      "caps a portrait spotlight feed at 62% of the stage height"
    );
    assert.true(
      railRect.height / presRect.height >= 0.35,
      "preserves usable height for the participant rail below a portrait feed"
    );
  });

  test("captions button renders beside screen share and toggles captions", async function (assert) {
    this.liveWebrtc.subtitlesAvailable = true;

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(
        `button[aria-label="${i18n("live.video.screen_share_start")}"] + .live-call-controls__captions-combo`
      )
      .exists("renders the captions button right after screen share");

    const toggle =
      ".live-call-controls__captions-combo .live-call-controls__combo-main";
    assert
      .dom(toggle)
      .doesNotHaveClass("--active", "starts inactive when captions are off");
    assert
      .dom(`${toggle} .d-icon-far-closed-captioning`)
      .exists("renders the outline captions icon when captions are off");

    await click(toggle);
    assert
      .dom(toggle)
      .hasClass("--active", "marks the captions button active when enabled");
    assert
      .dom(`${toggle} .d-icon-closed-captioning`)
      .exists("switches to the solid captions icon when enabled");
  });

  test("captions menu exposes transcript recording, draft link, and caption settings", async function (assert) {
    this.owner.lookup("service:capabilities").viewport = { sm: true, md: true };
    this.liveWebrtc.subtitlesAvailable = true;
    const modalStub = this.owner.lookup("service:modal");
    const showSpy = sinon.spy(modalStub, "show");

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );

    await click(".live-room-menu-trigger");
    assert
      .dom("[data-content][data-identifier='live-room-menu']")
      .doesNotIncludeText(
        i18n("live.transcript.start"),
        "removes transcript recording from the overflow menu"
      );

    await click("button[data-identifier='live-captions-menu']");
    assert
      .dom(".live-call-controls__transcript-toggle")
      .hasText(
        i18n("live.transcript.start"),
        "shows Record transcript under the captions menu"
      );
    assert
      .dom(".live-call-controls__transcript-toggle .d-icon-far-file-lines")
      .exists("uses a distinct icon for transcript recording");
    assert
      .dom(
        ".live-call-controls__captions-combo .live-call-controls__combo-caret"
      )
      .doesNotHaveClass(
        "--recording",
        "does not highlight the caret when transcript recording is off"
      );
    assert
      .dom(".live-call-controls__transcript-draft")
      .doesNotExist("hides draft link before entries exist");

    await click(".live-call-controls__transcript-toggle");
    assert.deepEqual(
      this.liveWebrtc.toggledTranscriptRoomIds,
      [this.room.id],
      "calls toggleTranscriptRecording for the current room"
    );

    this.liveWebrtc.transcriptEntries = [{ text: "hello" }];
    this.liveWebrtc.transcriptEntriesRoomId = this.room.id;
    await settled();

    assert
      .dom(
        ".live-call-controls__captions-combo .live-call-controls__combo-caret"
      )
      .hasClass(
        "--recording",
        "highlights the caret while transcript recording is active"
      );

    await click("button[data-identifier='live-captions-menu']");
    assert
      .dom(".live-call-controls__transcript-toggle")
      .hasClass("--recording", "marks the toggle while recording")
      .hasText(i18n("live.transcript.stop"));
    assert
      .dom(".live-call-controls__transcript-draft")
      .hasText(i18n("live.transcript.stop_and_open"));
    assert
      .dom(".live-call-controls__transcript-draft .d-icon-up-right-from-square")
      .exists("uses an open icon for the transcript draft action");

    await click(".live-call-controls__transcript-draft");
    assert.strictEqual(
      this.liveWebrtc.openedTranscriptDraftCount,
      1,
      "opens the transcript draft when clicked"
    );

    await click("button[data-identifier='live-captions-menu']");
    await click(
      `[data-content][data-identifier='live-captions-menu'] button:has(.d-icon-sliders)`
    );
    assert.true(
      showSpy.calledOnceWithExactly(LiveCaptionSettingsModal),
      "opens the caption settings modal"
    );
  });

  test("camera submenu includes a keep camera while screen sharing checkbox", async function (assert) {
    this.owner.lookup("service:capabilities").viewport = { sm: true, md: true };
    sinon.stub(navigator.mediaDevices, "enumerateDevices").resolves([]);

    await render(
      <template>
        <DMenus />
        <LiveRoomPage @room={{this.room}} />
      </template>
    );

    await click("button[data-identifier='live-video-menu']");
    const checkbox = ".live-call-menu__keep-camera";
    assert
      .dom(checkbox)
      .exists("renders the keep camera while screen sharing item")
      .hasText(i18n("live.video.keep_camera_while_screen_sharing"))
      .hasAttribute("role", "checkbox")
      .hasAttribute("aria-checked", "true")
      .hasClass("--checked");
    assert
      .dom(`${checkbox} .d-icon-far-square-check`)
      .exists("shows a checked box icon when enabled");

    await click(checkbox);
    assert.false(
      this.liveWebrtc.keepCameraWhileScreenSharing,
      "toggles the service preference off"
    );
    assert
      .dom(checkbox)
      .hasAttribute("aria-checked", "false")
      .doesNotHaveClass("--checked");
    assert
      .dom(`${checkbox} .d-icon-far-square`)
      .exists("shows an unchecked box icon when disabled");
  });

  test("renders separate screen and camera tiles when a participant publishes both", async function (assert) {
    const camStream = { id: "bob-cam", getVideoTracks: () => [{ id: "c1" }] };
    const screenStream = {
      id: "bob-screen",
      getVideoTracks: () => [{ id: "s1" }],
    };
    const attached = new Map();
    this.liveWebrtc.remoteStreamFor = (_roomId, userId) =>
      userId === 2 ? camStream : { id: `stream-${userId}` };
    this.liveWebrtc.remoteScreenStreamFor = (_roomId, userId) =>
      userId === 2 ? screenStream : null;
    this.liveWebrtc.attachVideoStream = (stream, element) => {
      const tile = element.closest(".live-video-tile");
      attached.set(`${tile.dataset.userId}:${tile.dataset.tileKind}`, stream);
    };

    this.room.active_participants[1].is_video_on = true;
    this.room.active_participants[1].is_screen_sharing = true;
    this.liveRooms.rooms = [this.room];

    await render(<template><LiveRoomPage @room={{this.room}} /></template>);

    assert
      .dom(".live-room-page")
      .hasClass("--presentation", "switches to presentation layout");
    assert
      .dom(
        ".live-room-page__presentation-main .live-video-tile[data-user-id='2'][data-tile-kind='screen']"
      )
      .exists("features the screen share tile in presentation main");
    assert
      .dom(
        ".live-room-page__presentation-rail .live-video-tile[data-user-id='2'][data-tile-kind='camera']"
      )
      .exists("keeps the presenter's camera tile visible in the rail");
    assert.strictEqual(
      attached.get("2:screen"),
      screenStream,
      "binds the screen stream to the screen tile"
    );
    assert.strictEqual(
      attached.get("2:camera"),
      camStream,
      "binds the camera stream to the camera tile"
    );
  });
});
