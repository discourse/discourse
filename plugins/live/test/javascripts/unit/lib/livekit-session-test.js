import { module, test } from "qunit";
import LivekitRoomSession from "discourse/plugins/live/discourse/lib/live/livekit-session";

function buildFakeSdk() {
  const RoomEvent = {
    ParticipantConnected: "participantConnected",
    TrackSubscribed: "trackSubscribed",
    TrackUnsubscribed: "trackUnsubscribed",
    TrackPublished: "trackPublished",
    ParticipantDisconnected: "participantDisconnected",
    ParticipantPermissionsChanged: "participantPermissionsChanged",
    Disconnected: "disconnected",
    Reconnecting: "reconnecting",
    Reconnected: "reconnected",
  };

  const Track = {
    Source: {
      Camera: "camera",
      Microphone: "microphone",
      ScreenShare: "screen_share",
      ScreenShareAudio: "screen_share_audio",
    },
  };

  const VideoQuality = { LOW: 0, MEDIUM: 1, HIGH: 2 };

  const DisconnectReason = {
    CLIENT_INITIATED: 1,
    DUPLICATE_IDENTITY: 2,
    1: "CLIENT_INITIATED",
    2: "DUPLICATE_IDENTITY",
  };

  class FakeRoom {
    static latest = null;
    remoteParticipants = new Map();
    #handlers = new Map();

    constructor() {
      FakeRoom.latest = this;
      this.localParticipant = {
        async publishTrack() {
          return { track: { mediaStreamTrack: null } };
        },
        async unpublishTrack() {},
      };
    }

    on(event, handler) {
      const list = this.#handlers.get(event) || [];
      list.push(handler);
      this.#handlers.set(event, list);
      return this;
    }

    emit(event, ...args) {
      (this.#handlers.get(event) || []).forEach((handler) => handler(...args));
    }

    async connect() {}
    async disconnect() {}
    removeAllListeners() {
      this.#handlers.clear();
    }
  }

  return {
    sdk: { Room: FakeRoom, RoomEvent, Track, VideoQuality, DisconnectReason },
    FakeRoom,
  };
}

function makePublication({ kind, source, isSubscribed = true }) {
  const calls = { subscribed: [], quality: [] };
  return {
    kind,
    source,
    isSubscribed,
    calls,
    setSubscribed(value) {
      this.isSubscribed = value;
      calls.subscribed.push(value);
    },
    setVideoQuality(quality) {
      calls.quality.push(quality);
    },
  };
}

module("Unit | Lib | livekit-session", function () {
  test("self OBS never subscribes to audio, previews video, and syncs state", async function (assert) {
    const { sdk, FakeRoom } = buildFakeSdk();
    const localObsTracks = [];
    const stateChanges = [];
    const onTrackCalls = [];

    const session = new LivekitRoomSession({
      roomId: 1,
      currentUserId: 10,
      loadSdk: async () => sdk,
      onTrack: (...args) => onTrackCalls.push(args),
      onParticipantGone: () => {},
      onParticipantMediaGone: () => {},
      onLocalObsVideoTrack: (roomId, track) =>
        localObsTracks.push({ roomId, track }),
      onSelfObsStateChange: (roomId, connected) =>
        stateChanges.push({ roomId, connected }),
      onDisconnected: () => {},
      onConnectionChange: () => {},
      getVideoPublisherCount: () => 8,
    });

    await session.connect("wss://livekit.example.com", "token");
    session.setVideoSubscriptionsEnabled(true);
    const room = FakeRoom.latest;
    const selfObsParticipant = {
      identity: "obs:10",
      trackPublications: new Map(),
    };

    room.emit(sdk.RoomEvent.ParticipantConnected, selfObsParticipant);

    const audioPub = makePublication({
      kind: "audio",
      source: sdk.Track.Source.Microphone,
    });
    room.emit(sdk.RoomEvent.TrackPublished, audioPub, selfObsParticipant);
    assert.deepEqual(
      audioPub.calls.subscribed,
      [false],
      "unsubscribes from self OBS audio on publish"
    );

    room.emit(
      sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: { id: "a1" } },
      audioPub,
      selfObsParticipant
    );
    assert.strictEqual(
      onTrackCalls.length,
      0,
      "does not route self OBS audio to onTrack"
    );

    const videoTrack = { id: "v1" };
    const videoPub = makePublication({
      kind: "video",
      source: sdk.Track.Source.Camera,
    });
    room.emit(
      sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: videoTrack },
      videoPub,
      selfObsParticipant
    );
    assert.deepEqual(
      videoPub.calls.quality,
      [sdk.VideoQuality.HIGH],
      "requests HIGH quality for OBS video even when tagged Camera"
    );
    assert.deepEqual(
      localObsTracks,
      [{ roomId: 1, track: videoTrack }],
      "surfaces self OBS video track for local preview"
    );

    room.emit(sdk.RoomEvent.ParticipantDisconnected, selfObsParticipant);
    assert.strictEqual(
      localObsTracks.at(-1).track,
      null,
      "clears local preview on disconnect"
    );
    assert.deepEqual(
      stateChanges.at(-1),
      { roomId: 1, connected: false },
      "syncs self OBS disconnected state"
    );
  });

  test("remote OBS watch-gates all tracks, routes audio as screen audio, and calls removeMedia", async function (assert) {
    const { sdk, FakeRoom } = buildFakeSdk();
    const onTrackCalls = [];
    const goneCalls = [];
    const mediaGoneCalls = [];

    const session = new LivekitRoomSession({
      roomId: 1,
      currentUserId: 10,
      loadSdk: async () => sdk,
      onTrack: (...args) => onTrackCalls.push(args),
      onParticipantGone: (roomId, userId) => goneCalls.push({ roomId, userId }),
      onParticipantMediaGone: (roomId, userId, options) =>
        mediaGoneCalls.push({ roomId, userId, options }),
      onDisconnected: () => {},
      onConnectionChange: () => {},
      getVideoPublisherCount: () => 8,
    });

    await session.connect("wss://livekit.example.com", "token");
    const room = FakeRoom.latest;
    const remoteObs = { identity: "obs:20", trackPublications: new Map() };

    const audioPub = makePublication({
      kind: "audio",
      source: sdk.Track.Source.Microphone,
    });
    const videoPub = makePublication({
      kind: "video",
      source: sdk.Track.Source.Camera,
    });

    room.emit(sdk.RoomEvent.TrackPublished, audioPub, remoteObs);
    room.emit(sdk.RoomEvent.TrackPublished, videoPub, remoteObs);
    assert.deepEqual(
      audioPub.calls.subscribed,
      [false],
      "watch-gates WHIP passthrough OBS audio tagged Microphone"
    );
    assert.deepEqual(
      videoPub.calls.subscribed,
      [false],
      "watch-gates WHIP passthrough OBS video tagged Camera"
    );

    session.setVideoSubscriptionsEnabled(true);
    room.emit(
      sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: { id: "obs-a" } },
      audioPub,
      remoteObs
    );
    room.emit(
      sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: { id: "obs-v" } },
      videoPub,
      remoteObs
    );

    assert.deepEqual(
      onTrackCalls[0][3],
      [],
      "passes empty streams array so OBS audio is routed to screenAudioStream"
    );
    assert.deepEqual(
      onTrackCalls[0][5],
      { owner: "obs" },
      "marks OBS tracks with obs owner"
    );
    assert.strictEqual(
      onTrackCalls[0][1],
      20,
      "maps obs:20 back to human userId 20"
    );
    assert.deepEqual(
      videoPub.calls.quality,
      [sdk.VideoQuality.HIGH],
      "keeps remote OBS video at HIGH quality regardless of publisher count"
    );

    remoteObs.trackPublications.set("video", videoPub);
    videoPub.isSubscribed = true;
    room.emit(
      sdk.RoomEvent.TrackUnsubscribed,
      { kind: "audio" },
      audioPub,
      remoteObs
    );
    assert.strictEqual(goneCalls.length, 0, "never calls onParticipantGone");
    assert.deepEqual(mediaGoneCalls.at(-1), {
      roomId: 1,
      userId: 20,
      options: { keepVideo: true, owner: "obs" },
    });

    room.emit(sdk.RoomEvent.ParticipantDisconnected, remoteObs);
    assert.strictEqual(
      goneCalls.length,
      0,
      "disconnecting remote OBS never removes human mic stream"
    );
    assert.deepEqual(mediaGoneCalls.at(-1), {
      roomId: 1,
      userId: 20,
      options: { owner: "obs" },
    });
  });
});
