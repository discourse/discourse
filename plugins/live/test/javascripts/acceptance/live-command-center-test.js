import { tracked } from "@glimmer/tracking";
import { getOwner } from "@ember/owner";
import {
  click,
  currentURL,
  fillIn,
  find,
  findAll,
  settled,
  triggerKeyEvent,
  visit,
} from "@ember/test-helpers";
import { test } from "qunit";
import sinon from "sinon";
import {
  acceptance,
  metaModifier,
} from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";

function buildOpenRoom(overrides = {}) {
  return {
    id: 1,
    name: "Watercooler",
    slug: "watercooler",
    public: true,
    room_type: "open",
    video_enabled: true,
    video_allowed: true,
    screen_share_allowed: true,
    active_participants: [
      {
        id: 2,
        username: "jane",
        name: "Jane",
        avatar_template: "/letter_avatar_proxy/v4/letter/j/{size}.png",
      },
    ],
    ...overrides,
  };
}

function buildStageRoom(overrides = {}) {
  return {
    id: 2,
    name: "Town Hall",
    slug: "town-hall",
    public: true,
    room_type: "stage",
    creator_id: 99,
    speak_requests_enabled: true,
    video_enabled: true,
    video_allowed: true,
    screen_share_allowed: true,
    active_participants: [],
    ...overrides,
  };
}

function stubActiveCallMedia(owner, roomId) {
  const liveWebrtc = owner.lookup("service:live-webrtc");
  const canToggleCamera = tracked(true);
  const localVideoKind = tracked(null);
  const subtitlesAvailable = tracked(false);
  liveWebrtc.activeRoomId = roomId;
  sinon.stub(liveWebrtc, "canPublishCamera").returns(true);
  sinon.stub(liveWebrtc, "canPublishScreen").returns(true);
  sinon.stub(liveWebrtc, "canToggleCamera").get(() => canToggleCamera.value);
  sinon.stub(liveWebrtc, "localVideoKind").get(() => localVideoKind.value);
  sinon.stub(liveWebrtc, "screenShareSupported").get(() => true);
  sinon
    .stub(liveWebrtc, "subtitlesAvailable")
    .get(() => subtitlesAvailable.value);
  return { liveWebrtc, canToggleCamera, localVideoKind, subtitlesAvailable };
}

acceptance("Live | Command center", function (needs) {
  needs.user();
  needs.settings({ live_enabled: true, enable_command_center: true });

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/live/rooms.json", () =>
      helper.response({
        rooms: [buildOpenRoom(), buildStageRoom()],
        can_create_room: false,
      })
    );

    server.get("/live/rooms/watercooler.json", () =>
      helper.response({ room: buildOpenRoom() })
    );
  });

  test("matches open and stage live rooms in main flow without broken navigation links", async function (assert) {
    await visit("/latest");
    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-group="live-call"]')
      .doesNotExist("does not show active call actions when not in a call");
    assert
      .dom('[data-group="navigation"] a[href="#"]')
      .doesNotExist("does not surface non-navigable # sidebar links");

    await fillIn(".command-center__input", "water");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .exists("surfaces matching open room under Live rooms group");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .hasAttribute("href", "/live/r/watercooler", "links to live room route");
    assert
      .dom(
        '[data-group="live"] [data-command-id="live:room:1"] .command-center__item-subtitle'
      )
      .doesNotExist("does not render subtitle on open live room items");

    await fillIn(".command-center__input", "hall");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:2"]')
      .exists("surfaces matching stage room under Live rooms group");
    assert
      .dom(
        '[data-group="live"] [data-command-id="live:room:2"] .command-center__item-subtitle'
      )
      .doesNotExist("does not render subtitle on stage live room items");

    await fillIn(".command-center__input", "jane");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .exists("matches room by active participant username");
  });

  test("prioritizes primary active call actions and tracks live state", async function (assert) {
    await visit("/latest");
    const owner = getOwner(this);
    const { liveWebrtc, canToggleCamera, localVideoKind } = stubActiveCallMedia(
      owner,
      1
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert.strictEqual(
      find("[data-group]")?.dataset.group,
      "live-call",
      "places Live call group first on empty query"
    );
    assert
      .dom('[data-group="live-call"] .command-center__group-label')
      .hasText(
        i18n("live.command_center.active_call_group"),
        "renders Live call group heading"
      );
    assert.deepEqual(
      findAll('[data-group="live-call"] .command-center__item').map(
        (el) => el.dataset.commandId
      ),
      [
        "live:call:toggle-mute",
        "live:call:toggle-camera",
        "live:call:toggle-screen-share",
        "live:call:toggle-deafen",
        "live:call:open-room",
        "live:call:leave",
      ],
      "renders all six primary call actions in order"
    );
    assert
      .dom('[data-command-id="live:call:toggle-mute"]')
      .includesText(i18n("live.room.mic_on"), "shows mute label while unmuted");
    assert
      .dom(
        '[data-command-id="live:call:toggle-mute"] .command-center__item-shortcut'
      )
      .exists("displays mute shortcut");
    assert
      .dom(
        '[data-command-id="live:call:toggle-camera"] .command-center__item-shortcut'
      )
      .exists("displays camera shortcut when camera toggle shortcut is active");

    liveWebrtc.audioEnabled = false;
    localVideoKind.value = "camera";
    liveWebrtc.deafened = true;
    await settled();

    assert
      .dom('[data-command-id="live:call:toggle-mute"]')
      .includesText(
        i18n("live.room.mic_off"),
        "updates label when microphone is muted"
      );
    assert
      .dom('[data-command-id="live:call:toggle-mute"] .d-icon-microphone')
      .exists("updates icon when microphone is muted");
    assert
      .dom('[data-command-id="live:call:toggle-camera"]')
      .includesText(
        i18n("live.video.camera_off"),
        "updates label when camera is active"
      );
    assert
      .dom('[data-command-id="live:call:toggle-deafen"]')
      .includesText(
        i18n("live.room.deafen_off"),
        "updates label when deafened"
      );

    localVideoKind.value = "screen";
    await settled();

    assert
      .dom('[data-command-id="live:call:toggle-screen-share"]')
      .includesText(
        i18n("live.video.screen_share_stop"),
        "updates label when screen share is active"
      );

    liveWebrtc.pttEnabled = true;
    localVideoKind.value = null;
    canToggleCamera.value = false;
    await settled();

    assert
      .dom('[data-command-id="live:call:toggle-mute"]')
      .doesNotExist("hides mute action while Push to Talk is enabled");
    assert
      .dom('[data-command-id="live:call:toggle-camera"]')
      .exists("keeps camera action when publishing is allowed");
    assert
      .dom(
        '[data-command-id="live:call:toggle-camera"] .command-center__item-shortcut'
      )
      .doesNotExist("omits camera shortcut when shortcut is unavailable");

    await fillIn(".command-center__input", "water");
    assert
      .dom('[data-group="live"] [data-command-id="live:room:1"]')
      .exists(
        "keeps room link in Live rooms group without deduplicating open-room action"
      );

    await fillIn(".command-center__input", ">");
    assert.strictEqual(
      find("[data-group]")?.dataset.group,
      "live-call",
      "surfaces Live call group first in commands mode"
    );
  });

  test("exposes captions and transcript recording actions when subtitles are available", async function (assert) {
    await visit("/latest");
    const owner = getOwner(this);
    const { liveWebrtc, subtitlesAvailable } = stubActiveCallMedia(owner, 1);
    const subtitlesEnabled = tracked(false);
    const transcribing = tracked(false);
    subtitlesAvailable.value = true;

    sinon
      .stub(liveWebrtc, "subtitlesEnabled")
      .get(() => subtitlesEnabled.value);
    sinon
      .stub(liveWebrtc, "isTranscribingRoom")
      .callsFake(() => transcribing.value);
    const toggleSubtitlesSpy = sinon
      .stub(liveWebrtc, "toggleSubtitles")
      .callsFake(() => {
        subtitlesEnabled.value = !subtitlesEnabled.value;
      });
    const toggleTranscriptSpy = sinon
      .stub(liveWebrtc, "toggleTranscriptRecording")
      .callsFake(() => {
        transcribing.value = !transcribing.value;
      });

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="live:call:toggle-captions"]')
      .includesText(i18n("live.caption_settings.turn_on"));
    assert
      .dom(
        '[data-command-id="live:call:toggle-captions"] .d-icon-closed-captioning'
      )
      .exists("shows the solid captions icon to turn captions on");
    assert
      .dom('[data-command-id="live:call:toggle-transcript"]')
      .includesText(i18n("live.transcript.start"));
    assert
      .dom(
        '[data-command-id="live:call:toggle-transcript"] .d-icon-far-file-lines'
      )
      .exists("shows the transcript icon to start recording");

    await click('[data-command-id="live:call:toggle-captions"]');
    assert.true(
      toggleSubtitlesSpy.calledOnce,
      "toggles captions when selected"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="live:call:toggle-captions"]')
      .includesText(i18n("live.caption_settings.turn_off"));
    assert
      .dom(
        '[data-command-id="live:call:toggle-captions"] .d-icon-far-closed-captioning'
      )
      .exists("shows the outline captions icon to turn captions off");

    await click('[data-command-id="live:call:toggle-transcript"]');
    assert.true(
      toggleTranscriptSpy.calledOnceWithExactly(1),
      "toggles transcript recording for the active room"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="live:call:toggle-transcript"]')
      .includesText(i18n("live.transcript.stop"));
    assert
      .dom('[data-command-id="live:call:toggle-transcript"] .d-icon-stop')
      .exists("shows the stop icon while recording a transcript");
  });

  test("executes media, view-switch, and leave actions from Command Center", async function (assert) {
    await visit("/latest");
    const owner = getOwner(this);
    const { liveWebrtc } = stubActiveCallMedia(owner, 1);

    const toggleMuteStub = sinon.stub(liveWebrtc, "toggleMute");
    const toggleCameraStub = sinon.stub(liveWebrtc, "toggleCamera");
    const toggleScreenShareStub = sinon.stub(liveWebrtc, "toggleScreenShare");
    const toggleDeafenStub = sinon.stub(liveWebrtc, "toggleDeafen");
    const leaveStub = sinon.stub(liveWebrtc, "leave");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:toggle-mute"]');
    assert.true(toggleMuteStub.calledOnce, "toggles microphone mute");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:toggle-camera"]');
    assert.true(toggleCameraStub.calledOnce, "toggles camera");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:toggle-screen-share"]');
    assert.true(toggleScreenShareStub.calledOnce, "toggles screen share");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:toggle-deafen"]');
    assert.true(toggleDeafenStub.calledOnce, "toggles deafen");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:open-room"]');
    assert.strictEqual(
      currentURL(),
      "/live/r/watercooler",
      "opens the active live room page"
    );

    liveWebrtc.setCallWidgetHidden(true);
    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="live:call:open-room"]')
      .doesNotExist("hides open room action while on the active room page");
    assert
      .dom('[data-command-id="live:call:picture-in-picture"]')
      .includesText(
        i18n("live.room.widget_mode"),
        "shows picture-in-picture action on the active room page"
      );

    await click('[data-command-id="live:call:picture-in-picture"]');
    assert.false(
      liveWebrtc.callWidgetHidden,
      "unhides the call widget when switching to picture-in-picture"
    );
    assert.strictEqual(
      currentURL(),
      "/latest",
      "returns to the previous route when docking into picture-in-picture"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:leave"]');
    assert.true(leaveStub.calledOnce, "leaves the active room");
    assert.strictEqual(
      leaveStub.firstCall.args[0].id,
      1,
      "passes the active room to leave"
    );
  });
});

acceptance("Live | Command center | Stage room", function (needs) {
  needs.user({ id: 19, admin: false });
  needs.settings({ live_enabled: true, enable_command_center: true });

  let requestToSpeakCalls = [];

  needs.pretender((server, helper) => {
    server.get("/u/search/users", () =>
      helper.response({ users: [], groups: [] })
    );

    server.get("/live/rooms.json", () =>
      helper.response({
        rooms: [
          buildStageRoom({
            active_participants: [
              {
                id: 19,
                username: "eviltrout",
                role: "participant",
                avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
              },
            ],
          }),
        ],
        can_create_room: false,
      })
    );

    server.post("/live/rooms/2/request_to_speak", () => {
      requestToSpeakCalls.push("POST");
      return helper.response({});
    });

    server.delete("/live/rooms/2/request_to_speak", () => {
      requestToSpeakCalls.push("DELETE");
      return helper.response({});
    });
  });

  test("shows stage listener hand-raise and speak-invitation actions", async function (assert) {
    requestToSpeakCalls = [];
    await visit("/latest");
    const owner = getOwner(this);
    const liveRooms = owner.lookup("service:live-rooms");
    const { liveWebrtc } = stubActiveCallMedia(owner, 2);

    const acceptStub = sinon.stub(liveWebrtc, "acceptSpeakInvitation");
    const declineStub = sinon.stub(liveWebrtc, "declineSpeakInvitation");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="live:call:toggle-mute"]')
      .doesNotExist("hides mute action for stage listener");
    assert
      .dom('[data-command-id="live:call:toggle-camera"]')
      .doesNotExist("hides camera action for stage listener");
    assert
      .dom('[data-command-id="live:call:toggle-screen-share"]')
      .doesNotExist("hides screen share action for stage listener");
    assert
      .dom('[data-command-id="live:call:toggle-raise-hand"]')
      .includesText(
        i18n("live.stage.raise_hand"),
        "shows raise hand action for stage listener"
      );

    await click('[data-command-id="live:call:toggle-raise-hand"]');
    assert.deepEqual(
      requestToSpeakCalls,
      ["POST"],
      "sends request to speak when raising hand"
    );

    liveRooms.upsertRoom(
      buildStageRoom({
        speak_requests_enabled: false,
        active_participants: [
          {
            id: 19,
            username: "eviltrout",
            role: "participant",
            hand_raised_at: 1700000000,
            speak_invited_at: 1700000010,
            avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
          },
        ],
      })
    );
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="live:call:toggle-raise-hand"]')
      .includesText(
        i18n("live.stage.lower_hand"),
        "shows lower hand when hand is raised even if new requests are paused"
      );
    assert
      .dom('[data-command-id="live:call:accept-speak-invitation"]')
      .includesText(
        i18n("live.stage.join_stage"),
        "shows join stage action when invited to speak"
      );
    assert
      .dom('[data-command-id="live:call:decline-speak-invitation"]')
      .includesText(
        i18n("live.command_center.decline_stage_invitation"),
        "shows decline invitation action when invited to speak"
      );

    await click('[data-command-id="live:call:toggle-raise-hand"]');
    assert.deepEqual(
      requestToSpeakCalls,
      ["POST", "DELETE"],
      "cancels speak request when lowering hand"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:accept-speak-invitation"]');
    assert.true(
      acceptStub.calledOnceWithExactly(2),
      "accepts the speak invitation for the stage room"
    );

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await click('[data-command-id="live:call:decline-speak-invitation"]');
    assert.true(
      declineStub.calledOnceWithExactly(2),
      "declines the speak invitation for the stage room"
    );

    liveRooms.upsertRoom(
      buildStageRoom({
        speak_requests_enabled: false,
        active_participants: [
          {
            id: 19,
            username: "eviltrout",
            role: "participant",
            avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
          },
        ],
      })
    );
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    assert
      .dom('[data-command-id="live:call:toggle-raise-hand"]')
      .doesNotExist(
        "hides raise hand when speak requests are paused and hand is down"
      );
  });

  test("shows move to audience action for non-creator stage speaker", async function (assert) {
    await visit("/latest");
    const owner = getOwner(this);
    const liveRooms = owner.lookup("service:live-rooms");
    const { liveWebrtc } = stubActiveCallMedia(owner, 2);
    const stepDownStub = sinon.stub(liveWebrtc, "stepDownFromStage");

    liveRooms.upsertRoom(
      buildStageRoom({
        creator_id: 99,
        active_participants: [
          {
            id: 19,
            username: "eviltrout",
            role: "speaker",
            avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
          },
        ],
      })
    );
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);

    assert
      .dom('[data-command-id="live:call:toggle-mute"]')
      .exists("shows mute action for stage speaker");
    assert
      .dom('[data-command-id="live:call:leave"]')
      .exists("keeps leave action within prioritized cap for stage speaker");
    assert
      .dom('[data-command-id="live:call:step-down"]')
      .doesNotExist("caps empty query prioritized group at six items");

    await fillIn(".command-center__input", "audience");
    assert
      .dom('[data-command-id="live:call:step-down"]')
      .includesText(
        i18n("live.stage.step_down"),
        "surfaces move to audience action when filtering"
      );

    await click('[data-command-id="live:call:step-down"]');
    assert.true(
      stepDownStub.calledOnceWithExactly(2),
      "steps down from stage when selected"
    );

    liveRooms.upsertRoom(
      buildStageRoom({
        creator_id: 19,
        active_participants: [
          {
            id: 19,
            username: "eviltrout",
            role: "speaker",
            avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
          },
        ],
      })
    );
    await settled();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "audience");
    assert
      .dom('[data-command-id="live:call:step-down"]')
      .doesNotExist("hides move to audience action for room creator");
  });
});

acceptance("Live | Command center | User actions", function (needs) {
  needs.user({ id: 19, username: "eviltrout", live_can_start_call: true });
  needs.settings({ live_enabled: true, enable_command_center: true });

  let callPayload = null;

  needs.pretender((server, helper) => {
    const users = [
      {
        id: 42,
        username: "gabriel",
        name: "Gabriel",
        avatar_template: "/letter_avatar_proxy/v4/letter/g/{size}.png",
      },
      {
        id: 19,
        username: "eviltrout",
        name: "Evil Trout",
        avatar_template: "/letter_avatar_proxy/v4/letter/e/{size}.png",
      },
      {
        id: -1,
        username: "system",
        name: "system",
        avatar_template: "/letter_avatar_proxy/v4/letter/s/{size}.png",
      },
    ];

    const callRoom = {
      id: 99,
      name: "📞 eviltrout + gabriel",
      slug: "call-gabriel",
      public: false,
      ephemeral: true,
      room_type: "open",
      active_participants: [],
    };

    server.get("/u/search/users", (request) => {
      const term = (request.queryParams.term || "").toLowerCase();
      return helper.response({
        users: users.filter((u) => u.username.toLowerCase().includes(term)),
        groups: [],
      });
    });

    server.get("/search/query", () =>
      helper.response({ posts: [], topics: [], users: [], groups: [] })
    );

    server.get("/live/rooms.json", () =>
      helper.response({ rooms: [], can_create_room: false })
    );

    server.post("/live/calls", (request) => {
      callPayload = request.requestBody;
      return helper.response({ room: callRoom });
    });

    server.get("/live/rooms/call-gabriel.json", () =>
      helper.response({ room: callRoom })
    );
  });

  test("adds Call user action to user submenu and starts a direct call", async function (assert) {
    callPayload = null;
    await visit("/latest");

    const owner = getOwner(this);
    const liveWebrtc = owner.lookup("service:live-webrtc");
    const joinStub = sinon.stub(liveWebrtc, "join").resolves();

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "gabriel");
    await click('[data-command-id="user:gabriel"]');

    assert
      .dom('[data-command-id="live:call:user:gabriel"]')
      .includesText(
        i18n("live.command_center.call_user", { username: "gabriel" }),
        "renders Call @gabriel action in user submenu"
      );
    assert
      .dom('[data-command-id="live:call:user:gabriel"] .d-icon-phone')
      .exists("renders phone icon for Call user action");

    const actionIds = findAll(
      '[data-group="actions"] .command-center__item'
    ).map((el) => el.dataset.commandId);
    assert.true(
      actionIds.indexOf("live:call:user:gabriel") <
        actionIds.indexOf("user:admin:gabriel"),
      "places Call action before admin action"
    );

    await click('[data-command-id="live:call:user:gabriel"]');

    assert.true(
      decodeURIComponent(callPayload).includes("username=gabriel"),
      "requests direct call for the selected user"
    );
    assert.true(joinStub.calledOnce, "joins the created call room");
    assert.strictEqual(
      joinStub.firstCall.args[0].id,
      99,
      "joins the returned call room"
    );
    assert.strictEqual(
      currentURL(),
      "/live/r/call-gabriel",
      "transitions to the call room page"
    );
  });

  test("omits Call user action for self, bots, and callers without permission", async function (assert) {
    await visit("/latest");
    const currentUser = getOwner(this).lookup("service:current-user");

    await triggerKeyEvent(document, "keydown", "K", metaModifier);
    await fillIn(".command-center__input", "eviltrout");
    await click('[data-command-id="user:eviltrout"]');
    assert
      .dom('[data-command-id="live:call:user:eviltrout"]')
      .doesNotExist("does not allow calling self");

    await click(".command-center__scope-back");
    await fillIn(".command-center__input", "system");
    await click('[data-command-id="user:system"]');
    assert
      .dom('[data-command-id="live:call:user:system"]')
      .doesNotExist("does not allow calling bot user");

    await click(".command-center__scope-back");
    currentUser.set("live_can_start_call", false);
    await fillIn(".command-center__input", "gabriel");
    await click('[data-command-id="user:gabriel"]');
    assert
      .dom('[data-command-id="live:call:user:gabriel"]')
      .doesNotExist("omits Call action when caller lacks permission");
  });
});
