import { run } from "@ember/runloop";
import Service from "@ember/service";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import Site from "discourse/models/site";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";
import {
  setLivekitReconnectDelaysForTesting,
  setLivekitSdkLoaderForTesting,
} from "discourse/plugins/live/discourse/lib/live/livekit-session";
import { setPeerTimingForTesting } from "discourse/plugins/live/discourse/lib/live/peer-manager";

// Park the mesh peer machinery's wall-clock timers far outside any test's
// window. This suite mostly runs on the livekit transport, but its mesh
// tests still create peers whose fallback-offer/restart timers would
// otherwise fire mid-test under CI load (QUnit shuffles test order every
// run, so a late firing poisons whichever test happens to be running).
const SAFE_PEER_TIMING = {
  offerRetryBaseDelayMs: 60_000,
  maxOfferRetryDelayMs: 60_000,
  restartImmediateDelayMs: 60_000,
  restartDisconnectedDelayMs: 60_000,
  maxRestartDelayMs: 60_000,
  connectionTimeoutMs: 60_000,
  connectingTimeoutMs: 60_000,
};

class LiveRoomsStub extends Service {
  signalSubscriptions = [];
  #roomHandlers = new Map();
  #roomsById = new Map();

  seedRoom(room) {
    this.#roomsById.set(room.id, room);
  }

  roomById(id) {
    return this.#roomsById.get(id);
  }

  registerRoomHandler(roomId, callback) {
    let callbacks = this.#roomHandlers.get(roomId);

    if (!callbacks) {
      callbacks = new Set();
      this.#roomHandlers.set(roomId, callbacks);
    }

    callbacks.add(callback);
  }

  unregisterRoomHandler(roomId, callback) {
    const callbacks = this.#roomHandlers.get(roomId);
    if (!callbacks) {
      return;
    }

    callbacks.delete(callback);
    if (!callbacks.size) {
      this.#roomHandlers.delete(roomId);
    }
  }

  subscribeToSignals(roomId, lastId) {
    this.signalSubscriptions.push({ roomId, lastId });
  }

  emit(roomId, payload) {
    const room = this.#roomsById.get(roomId);

    if (payload.type === "participants" && room) {
      room.active_participants = payload.participants;
    }

    this.#roomHandlers.get(roomId)?.forEach((callback) => callback(payload));
  }

  addParticipant(roomId, participant) {
    const room = this.#roomsById.get(roomId);
    if (!room) {
      return;
    }

    const existing = room.active_participants || [];
    if (existing.some((entry) => Number(entry.id) === Number(participant.id))) {
      return;
    }

    room.active_participants = [...existing, participant];
  }

  removeParticipant(roomId, userId) {
    const room = this.#roomsById.get(roomId);
    if (!room) {
      return;
    }

    room.active_participants = (room.active_participants || []).filter(
      (participant) => Number(participant.id) !== Number(userId)
    );
  }

  setParticipantMuted() {}
  setParticipantDeafened() {}
  setParticipantSpeaking() {}
  setParticipantIdleState() {}
  setParticipantVideoState() {}
}

class RecordingToastsStub extends Service {
  errors = [];
  defaults = [];

  error(args) {
    this.errors.push(args);
  }

  success() {}

  default(args) {
    this.defaults.push(args);
  }
}

class FakeRTCPeerConnection {
  static created = 0;

  constructor() {
    FakeRTCPeerConnection.created++;
  }

  createDataChannel() {
    return { readyState: "open", close() {} };
  }

  addTrack() {
    return { track: null, async replaceTrack() {} };
  }

  addTransceiver() {
    return {
      direction: "sendrecv",
      sender: { track: null, async replaceTrack() {} },
      receiver: { track: null },
    };
  }

  getTransceivers() {
    return [];
  }

  getSenders() {
    return [];
  }

  async createOffer() {
    return { type: "offer", sdp: "fake-offer" };
  }

  async setLocalDescription() {}

  close() {}
}

// A minimal livekit-client stand-in exposing exactly the surface
// LivekitRoomSession touches, injected via the module test loader.
function buildFakeSdk() {
  const RoomEvent = {
    TrackSubscribed: "trackSubscribed",
    TrackUnsubscribed: "trackUnsubscribed",
    TrackPublished: "trackPublished",
    ParticipantDisconnected: "participantDisconnected",
    ParticipantPermissionsChanged: "participantPermissionsChanged",
    Disconnected: "disconnected",
    Reconnecting: "reconnecting",
    Reconnected: "reconnected",
  };

  const VideoQuality = {
    LOW: 0,
    MEDIUM: 1,
    HIGH: 2,
  };

  const DisconnectReason = {
    UNKNOWN_REASON: 0,
    CLIENT_INITIATED: 1,
    DUPLICATE_IDENTITY: 2,
    SERVER_SHUTDOWN: 3,
    0: "UNKNOWN_REASON",
    1: "CLIENT_INITIATED",
    2: "DUPLICATE_IDENTITY",
    3: "SERVER_SHUTDOWN",
  };

  const Track = {
    Source: {
      Camera: "camera",
      Microphone: "microphone",
      ScreenShare: "screen_share",
      ScreenShareAudio: "screen_share_audio",
    },
  };

  class VideoPreset {
    constructor(width, height, maxBitrate, maxFramerate) {
      this.width = width;
      this.height = height;
      this.encoding = { maxBitrate, maxFramerate };
    }
  }

  class FakeLivekitRoom {
    static instances = [];
    static connectErrors = [];
    static publishDelayMs = 0;

    options;
    connectCalls = [];
    disconnectCalls = 0;
    remoteParticipants = new Map();
    #handlers = new Map();

    constructor(options) {
      this.options = options;
      FakeLivekitRoom.instances.push(this);

      const room = this;
      this.localParticipant = {
        published: [],
        unpublishCalls: [],
        async publishTrack(track, publishOptions) {
          if (FakeLivekitRoom.publishDelayMs) {
            await wait(FakeLivekitRoom.publishDelayMs);
          }
          const publication = {
            source: publishOptions?.source,
            options: publishOptions,
            track: {
              mediaStreamTrack: track,
              replaceCalls: [],
              async replaceTrack(newTrack) {
                this.mediaStreamTrack = newTrack;
                this.replaceCalls.push(newTrack);
              },
            },
          };
          room.localParticipant.published.push(publication);
          return publication;
        },
        async unpublishTrack(track, stopOnUnpublish) {
          room.localParticipant.unpublishCalls.push({ track, stopOnUnpublish });
          room.localParticipant.published =
            room.localParticipant.published.filter(
              (publication) => publication.track !== track
            );
        },
      };
    }

    on(event, handler) {
      const handlers = this.#handlers.get(event) || [];
      handlers.push(handler);
      this.#handlers.set(event, handlers);
      return this;
    }

    emit(event, ...args) {
      (this.#handlers.get(event) || []).forEach((handler) => handler(...args));
    }

    async connect(url, token) {
      this.connectCalls.push({ url, token });

      const error = FakeLivekitRoom.connectErrors.shift();
      if (error) {
        throw error;
      }
    }

    async disconnect() {
      this.disconnectCalls++;
    }

    removeAllListeners() {
      this.#handlers.clear();
    }
  }

  return {
    sdk: {
      Room: FakeLivekitRoom,
      RoomEvent,
      DisconnectReason,
      Track,
      VideoQuality,
      VideoPreset,
      isBrowserSupported: () => true,
    },
    FakeLivekitRoom,
  };
}

function createFakeRemotePublication(source, kind) {
  return {
    source,
    kind,
    isSubscribed: true,
    subscribedCalls: [],
    qualityCalls: [],
    setSubscribed(value) {
      this.isSubscribed = value;
      this.subscribedCalls.push(value);
    },
    setVideoQuality(quality) {
      this.qualityCalls.push(quality);
    },
  };
}

function wait(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitUntil(callback, timeout = 500) {
  const startedAt = Date.now();

  while (!callback()) {
    if (Date.now() - startedAt > timeout) {
      throw new Error("Timed out waiting for condition");
    }
    await wait(10);
  }
}

function createFakeTrack(id, kind = "audio") {
  return {
    id,
    kind,
    enabled: true,
    stop() {},
    addEventListener() {},
  };
}

function createFakeStream(id, track) {
  return {
    id,
    getTracks() {
      return [track];
    },
    getAudioTracks() {
      return [track];
    },
  };
}

function createFakeMediaStream(id, tracks) {
  return {
    id,
    getTracks: () => [...tracks],
    getAudioTracks: () => tracks.filter((track) => track.kind === "audio"),
    getVideoTracks: () => tracks.filter((track) => track.kind === "video"),
  };
}

function installFakeAudioEnvironment({ rawStream, processedStream }) {
  const originalAudioContext = globalThis.AudioContext;
  const originalAudioWorkletNode = globalThis.AudioWorkletNode;
  const originalRequestAnimationFrame = window.requestAnimationFrame;
  const originalCancelAnimationFrame = window.cancelAnimationFrame;
  const originalWindowAudioContext = window.AudioContext;
  const originalWindowWebkitAudioContext = window.webkitAudioContext;
  const originalGetUserMedia = navigator.mediaDevices?.getUserMedia;

  class FakeAudioContext {
    currentTime = 0;
    state = "running";
    destination = {};
    audioWorklet = {
      addModule: async () => {},
    };

    resume() {
      this.state = "running";
      return Promise.resolve();
    }

    createMediaStreamSource() {
      return {
        connect(target) {
          return target;
        },
        disconnect() {},
      };
    }

    createAnalyser() {
      return {
        fftSize: 0,
        frequencyBinCount: 32,
        getByteTimeDomainData(array) {
          array.fill(128);
        },
      };
    }

    createMediaStreamDestination() {
      return { stream: processedStream };
    }

    createOscillator() {
      return {
        frequency: { value: 0 },
        connect(target) {
          return target;
        },
        start() {},
        stop() {},
      };
    }

    createGain() {
      return {
        gain: {
          setValueAtTime() {},
          exponentialRampToValueAtTime() {},
        },
        connect(target) {
          return target;
        },
      };
    }

    close() {
      return Promise.resolve();
    }
  }

  // Mirrors the DTLN worklet protocol: the manager posts the wasm bytes and
  // waits for "ready" before publishing the suppressed stream.
  class FakeAudioWorkletNode {
    port = {
      onmessage: null,
      postMessage: (data) => {
        if (data?.type === "init") {
          Promise.resolve().then(() =>
            this.port.onmessage?.({ data: { type: "ready" } })
          );
        }
      },
    };

    connect(target) {
      return target;
    }

    disconnect() {}
  }

  // The gem-vendored asset base the loaders read at runtime.
  Site.current().set("live_assets_path", "/plugins/live/javascripts/0.0.0");

  const originalFetch = globalThis.fetch;
  const fakeFetch = (url, options) => {
    if (String(url).includes("/plugins/live/javascripts/")) {
      return Promise.resolve({
        ok: true,
        arrayBuffer: async () => new ArrayBuffer(8),
      });
    }
    return originalFetch(url, options);
  };

  globalThis.AudioContext = FakeAudioContext;
  globalThis.AudioWorkletNode = FakeAudioWorkletNode;
  globalThis.fetch = fakeFetch;
  window.AudioContext = FakeAudioContext;
  window.webkitAudioContext = FakeAudioContext;
  window.requestAnimationFrame = () => 1;
  window.cancelAnimationFrame = () => {};

  navigator.mediaDevices ||= {};
  navigator.mediaDevices.getUserMedia = async () => rawStream;

  return {
    restore() {
      globalThis.AudioContext = originalAudioContext;
      globalThis.AudioWorkletNode = originalAudioWorkletNode;
      globalThis.fetch = originalFetch;
      window.AudioContext = originalWindowAudioContext;
      window.webkitAudioContext = originalWindowWebkitAudioContext;
      window.requestAnimationFrame = originalRequestAnimationFrame;
      window.cancelAnimationFrame = originalCancelAnimationFrame;

      if (originalGetUserMedia) {
        navigator.mediaDevices.getUserMedia = originalGetUserMedia;
      } else {
        delete navigator.mediaDevices.getUserMedia;
      }
    },
  };
}

module("Live | Unit | Service | live-webrtc-livekit", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    setPeerTimingForTesting(SAFE_PEER_TIMING);
    this.currentUser = logIn(this.owner);
    this.currentUser.id = 10;
    this.keyValueStore = this.owner.lookup("service:key-value-store");
    this.cameraPreferenceKey = `voice-camera-enabled-${this.currentUser.id}`;
    this.keyValueStore.remove(this.cameraPreferenceKey);
    this.siteSettings = this.owner.lookup("service:site-settings");
    this.siteSettings.live_auto_status_enabled = true;
    this.siteSettings.live_video_max_publishers = 4;
    localStorage.removeItem("voice:noise-suppression");
    localStorage.removeItem("voice:noise-suppression-mode");

    this.owner.unregister("service:live-rooms");
    this.owner.register("service:live-rooms", LiveRoomsStub);
    this.owner.unregister("service:toasts");
    this.owner.register("service:toasts", RecordingToastsStub);

    this.rooms = this.owner.lookup("service:live-rooms");
    this.toasts = this.owner.lookup("service:toasts");
    this.room = {
      id: 1,
      name: "Live",
      room_type: "open",
      video_enabled: true,
      video_allowed: true,
      screen_share_allowed: true,
      membership: { role_name: "participant" },
      active_participants: [
        { id: this.currentUser.id, role: "participant" },
        { id: 2, role: "participant" },
      ],
    };
    this.rooms.seedRoom(this.room);

    ({ sdk: this.sdk, FakeLivekitRoom: this.FakeLivekitRoom } = buildFakeSdk());
    this.sdkLoads = 0;
    setLivekitSdkLoaderForTesting(async () => {
      this.sdkLoads++;
      return this.sdk;
    });
    setLivekitReconnectDelaysForTesting([0, 0, 0]);

    this.joinRequests = 0;
    this.leaveRequests = 0;
    pretender.post("/live/rooms/1/join", () => {
      this.joinRequests++;
      return response({
        transport: "livekit",
        livekit: { url: "wss://sfu.example.com", token: "token-1" },
        room: JSON.parse(JSON.stringify(this.room)),
      });
    });
    pretender.post("/live/rooms/1/toggle_mute", () => response({}));
    pretender.post("/live/rooms/1/signal", () => response({}));
    this.stateRequests = [];
    pretender.post("/live/rooms/1/state", (request) => {
      this.stateRequests.push(
        Object.fromEntries(new URLSearchParams(request.requestBody))
      );
      return response({});
    });
    pretender.delete("/live/rooms/1/leave", () => {
      this.leaveRequests++;
      return response({});
    });

    this.originalRTCPeerConnection = globalThis.RTCPeerConnection;
    this.originalMediaStream = globalThis.MediaStream;
    FakeRTCPeerConnection.created = 0;
    globalThis.RTCPeerConnection = FakeRTCPeerConnection;
    globalThis.MediaStream = class {
      constructor(tracks = []) {
        this.tracks = [...tracks];
      }

      getTracks() {
        return [...this.tracks];
      }

      getAudioTracks() {
        return this.tracks.filter((track) => track.kind === "audio");
      }

      getVideoTracks() {
        return this.tracks.filter((track) => track.kind === "video");
      }

      addTrack(track) {
        this.tracks.push(track);
      }

      removeTrack(track) {
        this.tracks = this.tracks.filter((existing) => existing !== track);
      }
    };

    const rawTrack = createFakeTrack("raw-track");
    this.rawTrack = rawTrack;
    this.rawStream = createFakeStream("raw-stream", rawTrack);
    this.processedTrack = createFakeTrack("processed-track");
    this.processedStream = createFakeStream(
      "processed-stream",
      this.processedTrack
    );
    this.audioEnvironment = installFakeAudioEnvironment({
      rawStream: this.rawStream,
      processedStream: this.processedStream,
    });

    // Video capture fakes on top of the audio environment: getUserMedia with
    // video constraints returns the fake camera, getDisplayMedia the fake
    // screen. audioEnvironment.restore() puts getUserMedia back.
    this.cameraTrack = createFakeTrack("camera-track", "video");
    this.cameraStream = createFakeMediaStream("camera-stream", [
      this.cameraTrack,
    ]);
    this.screenVideoTrack = createFakeTrack("screen-video-track", "video");
    this.screenAudioTrack = createFakeTrack("screen-audio-track", "audio");
    this.screenStream = createFakeMediaStream("screen-stream", [
      this.screenVideoTrack,
      this.screenAudioTrack,
    ]);
    const audioGetUserMedia = navigator.mediaDevices.getUserMedia;
    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video ? this.cameraStream : audioGetUserMedia(constraints);
    this.originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => this.screenStream;

    this.subject = this.owner.lookup("service:live-webrtc");
  });

  hooks.afterEach(function () {
    this.subject?.leave({ id: 1 }, { keepLocalStream: true });
    this.keyValueStore.remove(this.cameraPreferenceKey);

    setPeerTimingForTesting(null);
    setLivekitSdkLoaderForTesting(null);
    setLivekitReconnectDelaysForTesting(null);
    localStorage.removeItem("voice:noise-suppression");
    localStorage.removeItem("voice:noise-suppression-mode");
    this.audioEnvironment.restore();
    if (this.originalGetDisplayMedia) {
      navigator.mediaDevices.getDisplayMedia = this.originalGetDisplayMedia;
    } else {
      delete navigator.mediaDevices.getDisplayMedia;
    }
    globalThis.RTCPeerConnection = this.originalRTCPeerConnection;
    globalThis.MediaStream = this.originalMediaStream;
  });

  test("mesh rooms never load the LiveKit SDK", async function (assert) {
    pretender.post("/live/rooms/1/join", () =>
      response({
        transport: "mesh",
        room: JSON.parse(JSON.stringify(this.room)),
      })
    );

    await this.subject.join(this.room);
    await wait(50);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connected",
      "the mesh join completes normally"
    );
    assert.strictEqual(
      this.sdkLoads,
      0,
      "the SDK loader is never invoked for a mesh room"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      0,
      "no LiveKit room object is ever constructed"
    );
  });

  test("livekit join connects to the SFU and publishes the microphone", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    assert.strictEqual(this.sdkLoads, 1, "loads the SDK once");
    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connected",
      "the room reaches the connected state"
    );

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.deepEqual(
      lkRoom.options,
      { adaptiveStream: false, dynacast: true },
      "constructs the room with adaptiveStream off and dynacast on"
    );
    assert.deepEqual(
      lkRoom.connectCalls,
      [{ url: "wss://sfu.example.com", token: "token-1" }],
      "connects with the url and token from the join response"
    );

    const publication = lkRoom.localParticipant.published[0];
    assert.strictEqual(
      publication.track.mediaStreamTrack,
      this.rawTrack,
      "publishes the local microphone track"
    );
    assert.deepEqual(
      publication.options,
      { source: "microphone", dtx: true, red: true },
      "publishes as a DTX+RED microphone source"
    );

    assert.strictEqual(
      FakeRTCPeerConnection.created,
      0,
      "never creates mesh peer connections for a livekit room"
    );
  });

  test("joining an active room does not create a second LiveKit session", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    await this.subject.join(this.room);

    assert.strictEqual(
      this.joinRequests,
      1,
      "does not request a second room join"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "does not create a second media session with the same identity"
    );
  });

  test("noise suppression toggle replaces the published audio track", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    await this.subject.setNoiseSuppressionMode("ai:dtln");

    const publication =
      this.FakeLivekitRoom.instances[0].localParticipant.published[0];
    assert.deepEqual(
      publication.track.replaceCalls,
      [this.processedTrack],
      "moves the live publication onto the processed track"
    );
  });

  test("unmuting undoes a mute applied to the publication by the SFU", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const publication =
      this.FakeLivekitRoom.instances[0].localParticipant.published[0];
    let unmuteCalls = 0;
    publication.isMuted = false;
    publication.unmute = async () => {
      unmuteCalls++;
      publication.isMuted = false;
    };

    this.subject.toggleMute();
    publication.isMuted = true;
    this.subject.toggleMute();
    await wait(0);

    assert.true(this.subject.audioEnabled, "the local microphone is on");
    assert.strictEqual(unmuteCalls, 1, "unmutes the publication once");

    this.subject.toggleMute();
    this.subject.toggleMute();
    await wait(0);

    assert.strictEqual(
      unmuteCalls,
      1,
      "leaves a publication that is not muted alone"
    );
  });

  test("subscribed tracks land in the remote registry under numeric user ids", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    // Screen audio is watch-gated; the mic below is not.
    this.subject.setWatching(1, true);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const micTrack = createFakeTrack("remote-mic-2");
    lkRoom.emit(
      "trackSubscribed",
      { kind: "audio", mediaStreamTrack: micTrack, mediaStream: null },
      { source: "microphone" },
      { identity: "2" }
    );
    await wait(10);

    const stream = this.subject.remoteStreamFor(1, 2);
    assert.true(!!stream, "registers a stream keyed by the numeric user id");
    assert.deepEqual(
      stream.getTracks().map((track) => track.id),
      ["remote-mic-2"],
      "the stream carries the subscribed microphone track"
    );

    const screenAudioTrack = createFakeTrack("remote-screen-audio-2");
    lkRoom.emit(
      "trackSubscribed",
      {
        kind: "audio",
        mediaStreamTrack: screenAudioTrack,
        mediaStream: null,
      },
      { source: "screen_share_audio" },
      { identity: "2" }
    );
    await wait(10);

    assert.deepEqual(
      this.subject.remoteScreenAudioStreams.map(
        (screenStream) => screenStream.getTracks()[0].id
      ),
      ["remote-screen-audio-2"],
      "a screen-share-audio source keeps the bare-track convention and lands in the screen audio registry"
    );
    assert.deepEqual(
      this.subject
        .remoteStreamFor(1, 2)
        .getTracks()
        .map((track) => track.id),
      ["remote-mic-2"],
      "screen audio never clobbers the participant's voice stream"
    );
  });

  test("agent audio waits for authorization and follows roster role changes", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const track = {
      kind: "audio",
      mediaStreamTrack: createFakeTrack("agent-mic"),
      mediaStream: null,
    };
    const publication = {
      source: "microphone",
      track,
      setSubscribed(value) {
        if (!value) {
          this.track = null;
          lkRoom.emit("trackUnsubscribed", track, this, { identity: "-1400" });
        } else if (!this.track) {
          Promise.resolve().then(() => {
            this.track = track;
            lkRoom.emit("trackSubscribed", track, this, { identity: "-1400" });
          });
        }
      },
    };
    lkRoom.remoteParticipants.set("-1400", {
      identity: "-1400",
      trackPublications: new Map([["mic", publication]]),
    });
    lkRoom.emit("trackSubscribed", track, publication, { identity: "-1400" });
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "unknown agents cannot play audio"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        { id: -1400, role: "speaker", external_agent: true },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "roster admission recovers an already subscribed track"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        { id: -1400, role: "participant", external_agent: true },
      ],
    });
    await wait(10);
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "listener agents cannot play audio even in open rooms"
    );
    assert.strictEqual(
      publication.track,
      null,
      "demotion unsubscribes the microphone"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        { id: -1400, role: "speaker", external_agent: true },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "promotion restores the agent track"
    );
    this.rooms.emit(1, {
      type: "participants",
      participants: [{ id: this.currentUser.id }],
    });
    await wait(10);
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "exclusion removes agent audio"
    );
    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        { id: -1400, role: "speaker", external_agent: true },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "readmission subscribes to the retained microphone publication"
    );
  });

  test("dashboard agent audio follows the server identity mapping and moderation", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const track = {
      kind: "audio",
      mediaStreamTrack: createFakeTrack("agent-mic"),
      mediaStream: null,
    };
    const publication = {
      source: "microphone",
      track,
      setSubscribed(value) {
        if (!value) {
          this.track = null;
          lkRoom.emit("trackUnsubscribed", track, this, {
            identity: "agent-dashboard",
          });
        } else if (!this.track) {
          Promise.resolve().then(() => {
            this.track = track;
            lkRoom.emit("trackSubscribed", track, this, {
              identity: "agent-dashboard",
            });
          });
        }
      },
    };
    lkRoom.remoteParticipants.set("agent-dashboard", {
      identity: "agent-dashboard",
      trackPublications: new Map([["mic", publication]]),
    });
    lkRoom.emit("trackSubscribed", track, publication, {
      identity: "agent-dashboard",
    });
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "unknown agents cannot play audio"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        {
          id: -1400,
          role: "speaker",
          external_agent: true,
          livekit_identity: "agent-dashboard",
        },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "roster admission recovers an already subscribed track"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        {
          id: -1400,
          role: "participant",
          external_agent: true,
          livekit_identity: "agent-dashboard",
        },
      ],
    });
    await wait(10);
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "listener agents cannot play audio even in open rooms"
    );
    assert.strictEqual(
      publication.track,
      null,
      "demotion unsubscribes the microphone"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        {
          id: -1400,
          role: "speaker",
          external_agent: true,
          livekit_identity: "agent-dashboard",
        },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "promotion restores the agent track"
    );
    this.rooms.emit(1, {
      type: "participants",
      participants: [{ id: this.currentUser.id }],
    });
    await wait(10);
    assert.false(
      !!this.subject.remoteStreamFor(1, -1400),
      "exclusion removes agent audio"
    );
    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id },
        {
          id: -1400,
          role: "speaker",
          external_agent: true,
          livekit_identity: "agent-dashboard",
        },
      ],
    });
    await wait(10);
    assert.true(
      !!this.subject.remoteStreamFor(1, -1400),
      "readmission subscribes to the retained microphone publication"
    );
  });

  test("a participant expelled from the roster loses their media", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const subscribedCalls = [];
    lkRoom.remoteParticipants.set("2", {
      identity: "2",
      trackPublications: new Map([
        [
          "mic-sid",
          {
            setSubscribed(value) {
              subscribedCalls.push(value);
            },
          },
        ],
      ]),
    });

    lkRoom.emit(
      "trackSubscribed",
      {
        kind: "audio",
        mediaStreamTrack: createFakeTrack("remote-mic-2"),
        mediaStream: null,
      },
      { source: "microphone" },
      { identity: "2" }
    );
    await wait(10);

    assert.true(!!this.subject.remoteStreamFor(1, 2), "media is registered");

    this.rooms.emit(1, {
      type: "participants",
      participants: [{ id: this.currentUser.id, role: "participant" }],
    });
    await wait(20);

    assert.strictEqual(
      this.subject.remoteStreamFor(1, 2),
      undefined,
      "the registry entry is dropped when the roster no longer lists the user"
    );
    assert.deepEqual(
      subscribedCalls,
      [false],
      "their SFU subscriptions are dropped too"
    );
  });

  test("a duplicate-identity disconnect tears down locally without DELETE /leave", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    lkRoom.emit("disconnected", this.sdk.DisconnectReason.DUPLICATE_IDENTITY);
    await wait(50);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "the local call state is torn down"
    );
    assert.strictEqual(
      this.toasts.defaults.length,
      1,
      "the user is told the call moved to another tab"
    );

    // The deferred room teardown runs 500ms after leave.
    await wait(600);

    assert.strictEqual(
      this.leaveRequests,
      0,
      "no DELETE /leave is issued — the presence/session now belongs to the newer tab"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "no reconnection is attempted"
    );
  });

  test("a connect failure cleans up server presence and fails the join", async function (assert) {
    this.FakeLivekitRoom.connectErrors.push(new Error("firewall"));

    await this.subject.join(this.room);
    await wait(50);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "the join fails instead of leaving a half-joined room"
    );
    assert.strictEqual(
      this.leaveRequests,
      1,
      "tells the server we left so the roster doesn't carry a ghost"
    );
    assert.strictEqual(
      this.toasts.errors.length,
      1,
      "shows the unreachable-live-server toast"
    );
  });

  test("a terminal disconnect reconnects with a freshly minted token", async function (assert) {
    let mintCalls = 0;
    pretender.post("/live/rooms/1/livekit_token", () => {
      mintCalls++;
      return response({ url: "wss://sfu.example.com", token: "token-2" });
    });

    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    lkRoom.emit("disconnected", this.sdk.DisconnectReason.SERVER_SHUTDOWN);
    await waitUntil(() => this.FakeLivekitRoom.instances.length === 2);
    await wait(20);

    assert.strictEqual(mintCalls, 1, "mints one fresh token");

    const reconnectedRoom = this.FakeLivekitRoom.instances[1];
    assert.deepEqual(
      reconnectedRoom.connectCalls,
      [{ url: "wss://sfu.example.com", token: "token-2" }],
      "reconnects with the newly minted token"
    );
    assert.strictEqual(
      reconnectedRoom.localParticipant.published.length,
      1,
      "republishes the microphone after reconnecting"
    );
    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connected",
      "the call stays up"
    );
    assert.strictEqual(this.leaveRequests, 0, "never leaves the room");
  });

  test("the reconnect ladder stops immediately on 410 Gone", async function (assert) {
    let mintCalls = 0;
    pretender.post("/live/rooms/1/livekit_token", () => {
      mintCalls++;
      return response(410, { errors: ["room instance ended"] });
    });

    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    lkRoom.emit("disconnected", this.sdk.DisconnectReason.SERVER_SHUTDOWN);
    await waitUntil(() => this.subject.connectionStateFor(1) === "idle");
    await wait(20);

    assert.strictEqual(
      mintCalls,
      1,
      "gives up after the first 410 instead of burning the remaining attempts"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "never constructs a new SFU connection"
    );
    assert.strictEqual(
      this.leaveRequests,
      1,
      "leaves cleanly so stale presence and session rows get closed"
    );
    assert.strictEqual(this.toasts.defaults.length, 1, "offers a rejoin toast");
  });

  test("an exhausted reconnect ladder leaves the room", async function (assert) {
    let mintCalls = 0;
    pretender.post("/live/rooms/1/livekit_token", () => {
      mintCalls++;
      return response({ url: "wss://sfu.example.com", token: "token-2" });
    });
    await this.subject.join(this.room);
    await wait(50);

    this.FakeLivekitRoom.connectErrors.push(
      new Error("down"),
      new Error("down"),
      new Error("down")
    );

    const lkRoom = this.FakeLivekitRoom.instances[0];
    lkRoom.emit("disconnected", this.sdk.DisconnectReason.SERVER_SHUTDOWN);
    await waitUntil(() => this.subject.connectionStateFor(1) === "idle", 1000);
    await wait(20);

    assert.strictEqual(mintCalls, 3, "retries three times with fresh tokens");
    assert.strictEqual(
      this.leaveRequests,
      1,
      "leaves the room after exhausting the ladder"
    );
    assert.strictEqual(
      this.toasts.errors.length,
      1,
      "tells the user the connection could not be recovered"
    );
  });

  test("a remembered camera publishes after the LiveKit call becomes visible", async function (assert) {
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    await this.subject.join(this.room);
    this.subject.setWatching(1, true);

    // The camera state is broadcast before the track is published, so wait
    // on the publication itself.
    const lkRoom = this.FakeLivekitRoom.instances[0];
    const cameraPublication = () =>
      lkRoom.localParticipant.published.find(
        ({ track }) => track.mediaStreamTrack === this.cameraTrack
      );
    await waitUntil(cameraPublication);

    assert.notStrictEqual(
      cameraPublication(),
      undefined,
      "publishes the remembered camera track"
    );
    assert.deepEqual(
      this.stateRequests.at(-1),
      { video: "true", screen: "false" },
      "broadcasts the restored camera state"
    );
  });

  test("toggleCamera publishes a simulcast camera track and broadcasts state", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    await this.subject.toggleCamera();
    await wait(20);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const publication = lkRoom.localParticipant.published[1];
    assert.strictEqual(
      publication.track.mediaStreamTrack,
      this.cameraTrack,
      "publishes the camera track"
    );
    assert.propEqual(
      publication.options,
      {
        source: "camera",
        simulcast: true,
        videoEncoding: { maxBitrate: 1_200_000, maxFramerate: 24 },
        videoSimulcastLayers: [
          {
            width: 640,
            height: 360,
            encoding: { maxBitrate: 400_000, maxFramerate: 15 },
          },
          {
            width: 853,
            height: 480,
            encoding: { maxBitrate: 700_000, maxFramerate: 24 },
          },
        ],
      },
      "publishes simulcast layers from the camera encoding ladder"
    );
    assert.deepEqual(
      this.stateRequests.at(-1),
      { video: "true", screen: "false" },
      "broadcasts the video state exactly like mesh does"
    );

    await this.subject.toggleCamera();
    await wait(20);

    assert.deepEqual(
      lkRoom.localParticipant.unpublishCalls.map((call) => [
        call.track.mediaStreamTrack.id,
        call.stopOnUnpublish,
      ]),
      [["camera-track", false]],
      "unpublishes the camera without stopping the service-owned track"
    );
    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      1,
      "only the microphone remains published"
    );
    assert.deepEqual(
      this.stateRequests.at(-1),
      { video: "false", screen: "false" },
      "broadcasts the stopped state"
    );
    assert.strictEqual(
      FakeRTCPeerConnection.created,
      0,
      "video never creates mesh peer connections"
    );
  });

  test("a roster update during a camera publish does not publish it twice", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    this.FakeLivekitRoom.publishDelayMs = 30;
    const toggled = this.subject.toggleCamera();
    await wait(5);
    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id, role: "participant", is_video_on: true },
      ],
    });
    await toggled;
    await wait(80);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.strictEqual(
      lkRoom.localParticipant.published.filter(
        ({ source }) => source === "camera"
      ).length,
      1,
      "publishes the camera exactly once"
    );
  });

  test("toggleScreenShare publishes the screen track and content audio", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    await this.subject.toggleScreenShare();
    await wait(20);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const videoPublication = lkRoom.localParticipant.published[1];
    assert.strictEqual(
      videoPublication.track.mediaStreamTrack,
      this.screenVideoTrack,
      "publishes the screen video track"
    );
    assert.deepEqual(
      videoPublication.options,
      {
        source: "screen_share",
        simulcast: true,
        screenShareEncoding: { maxBitrate: 2_500_000, maxFramerate: 15 },
      },
      "publishes with the screenshare encoding preset"
    );

    const audioPublication = lkRoom.localParticipant.published[2];
    assert.strictEqual(
      audioPublication.track.mediaStreamTrack,
      this.screenAudioTrack,
      "publishes the screen audio track"
    );
    assert.deepEqual(
      audioPublication.options,
      { source: "screen_share_audio", dtx: false, audioBitrate: 128_000 },
      "publishes content audio without DTX and with the higher Opus ceiling"
    );
    assert.deepEqual(
      this.stateRequests.at(-1),
      { video: "false", screen: "true" },
      "broadcasts the screen-sharing state"
    );

    await this.subject.toggleScreenShare();
    await wait(20);

    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      1,
      "stopping the share unpublishes both screen tracks"
    );
    assert.deepEqual(
      lkRoom.localParticipant.unpublishCalls.map(
        (call) => call.stopOnUnpublish
      ),
      [false, false],
      "the service keeps ownership of the capture tracks"
    );
  });

  test("setWatching gates remote video subscriptions on the subscriber side", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const micPublication = createFakeRemotePublication("microphone", "audio");
    const cameraPublication = createFakeRemotePublication("camera", "video");
    const screenAudioPublication = createFakeRemotePublication(
      "screen_share_audio",
      "audio"
    );
    const publications = new Map([
      ["mic-sid", micPublication],
      ["camera-sid", cameraPublication],
      ["screen-audio-sid", screenAudioPublication],
    ]);
    lkRoom.remoteParticipants.set("2", {
      identity: "2",
      trackPublications: publications,
    });

    this.subject.setWatching(1, true);

    assert.deepEqual(
      cameraPublication.subscribedCalls,
      [true],
      "watching subscribes the camera"
    );
    assert.deepEqual(
      screenAudioPublication.subscribedCalls,
      [true],
      "watching subscribes screen audio"
    );

    this.subject.setWatching(1, false);

    assert.deepEqual(
      cameraPublication.subscribedCalls,
      [true, false],
      "leaving the page unsubscribes the camera"
    );
    assert.deepEqual(
      screenAudioPublication.subscribedCalls,
      [true, false],
      "leaving the page unsubscribes screen audio"
    );
    assert.deepEqual(
      micPublication.subscribedCalls,
      [],
      "microphone subscriptions are never gated"
    );

    const latePublication = createFakeRemotePublication("camera", "video");
    publications.set("late-camera-sid", latePublication);
    lkRoom.emit("trackPublished", latePublication, { identity: "2" });

    assert.deepEqual(
      latePublication.subscribedCalls,
      [false],
      "a camera published while not watching starts unsubscribed"
    );

    this.subject.setWatching(1, true);

    assert.deepEqual(
      latePublication.subscribedCalls,
      [false, true],
      "watching again picks the late publication up"
    );
  });

  test("subscriptions pick simulcast layers from the publisher count", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    this.subject.setWatching(1, true);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    const cameraPublication = createFakeRemotePublication("camera", "video");
    const screenPublication = createFakeRemotePublication(
      "screen_share",
      "video"
    );
    lkRoom.remoteParticipants.set("2", {
      identity: "2",
      trackPublications: new Map([
        ["camera-sid", cameraPublication],
        ["screen-sid", screenPublication],
      ]),
    });

    lkRoom.emit(
      "trackSubscribed",
      {
        kind: "video",
        mediaStreamTrack: createFakeTrack("remote-camera-2", "video"),
        mediaStream: null,
      },
      cameraPublication,
      { identity: "2" }
    );
    lkRoom.emit(
      "trackSubscribed",
      {
        kind: "video",
        mediaStreamTrack: createFakeTrack("remote-screen-2", "video"),
        mediaStream: null,
      },
      screenPublication,
      { identity: "2" }
    );
    await wait(10);

    assert.deepEqual(
      cameraPublication.qualityCalls,
      [2],
      "cameras subscribe at the HIGH layer in small rooms"
    );
    assert.deepEqual(
      screenPublication.qualityCalls,
      [2],
      "screenshares subscribe at the HIGH layer"
    );

    const participantsWithCameras = (count) => {
      const participants = [{ id: this.currentUser.id, role: "participant" }];
      for (let id = 2; id < count + 2; id++) {
        participants.push({ id, role: "participant", is_video_on: true });
      }
      return participants;
    };

    this.rooms.emit(1, {
      type: "participants",
      participants: participantsWithCameras(4),
    });
    await wait(20);

    assert.strictEqual(
      cameraPublication.qualityCalls.at(-1),
      1,
      "more than three publishers drops cameras to the MEDIUM layer"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: participantsWithCameras(7),
    });
    await wait(20);

    assert.strictEqual(
      cameraPublication.qualityCalls.at(-1),
      0,
      "more than six publishers drops cameras to the LOW layer"
    );
    assert.strictEqual(
      screenPublication.qualityCalls.at(-1),
      2,
      "screenshares stay on the HIGH layer regardless of room size"
    );
  });

  test("a stage promotion publishes the microphone without reconnecting", async function (assert) {
    this.room.room_type = "stage";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "listener" },
      { id: 2, role: "moderator" },
    ];

    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      0,
      "a stage listener publishes nothing"
    );

    this.rooms.emit(1, {
      type: "role_change",
      user_id: this.currentUser.id,
      role: "speaker",
    });
    await waitUntil(() => lkRoom.localParticipant.published.length === 1);

    const publication = lkRoom.localParticipant.published[0];
    assert.strictEqual(
      publication.track.mediaStreamTrack,
      this.rawTrack,
      "publishes the freshly acquired microphone"
    );
    assert.deepEqual(
      publication.options,
      { source: "microphone", dtx: true, red: true },
      "publishes it as a regular microphone source"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "the promotion never reconnects the media session"
    );
  });

  test("a stage demotion releases the microphone publication", async function (assert) {
    this.room.room_type = "stage";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "moderator" },
    ];

    await this.subject.join(this.room);
    await wait(50);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      1,
      "a speaker starts out publishing the microphone"
    );

    this.rooms.emit(1, {
      type: "role_change",
      user_id: this.currentUser.id,
      role: "listener",
    });
    await waitUntil(() => lkRoom.localParticipant.published.length === 0);

    assert.deepEqual(
      lkRoom.localParticipant.unpublishCalls.map(
        (call) => call.stopOnUnpublish
      ),
      [false],
      "the microphone is unpublished without the SDK stopping the track"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "the demotion never reconnects the media session"
    );
  });

  test("a stage demotion stops a live camera along with the microphone", async function (assert) {
    this.room.room_type = "stage";
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "moderator" },
    ];

    await this.subject.join(this.room);
    await wait(50);
    await this.subject.toggleCamera();
    await wait(20);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.deepEqual(
      lkRoom.localParticipant.published.map(
        (publication) => publication.source
      ),
      ["microphone", "camera"],
      "a publishing speaker holds both the microphone and camera publications"
    );

    this.rooms.emit(1, {
      type: "role_change",
      user_id: this.currentUser.id,
      role: "participant",
    });
    await waitUntil(() => lkRoom.localParticipant.published.length === 0);

    assert.false(
      lkRoom.localParticipant.published.some(
        (publication) => publication.source === "camera"
      ),
      "the camera publication is unpublished on demotion"
    );
    assert.strictEqual(
      this.subject.localVideoKind,
      null,
      "the local video capture is fully stopped"
    );
    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "the demotion never reconnects the media session"
    );
  });

  test("a ladder reconnect republishes the live camera", async function (assert) {
    pretender.post("/live/rooms/1/livekit_token", () =>
      response({ url: "wss://sfu.example.com", token: "token-2" })
    );

    await this.subject.join(this.room);
    await wait(50);
    await this.subject.toggleCamera();
    await wait(20);

    const lkRoom = this.FakeLivekitRoom.instances[0];
    lkRoom.emit("disconnected", this.sdk.DisconnectReason.SERVER_SHUTDOWN);
    await waitUntil(() => this.FakeLivekitRoom.instances.length === 2);
    await wait(20);

    const reconnectedRoom = this.FakeLivekitRoom.instances[1];
    assert.deepEqual(
      reconnectedRoom.localParticipant.published.map(
        (publication) => publication.source
      ),
      ["microphone", "camera"],
      "the new connection carries both the microphone and the camera"
    );
    assert.strictEqual(
      reconnectedRoom.localParticipant.published[1].track.mediaStreamTrack,
      this.cameraTrack,
      "the same capture track is republished"
    );
  });

  module("acquireVideoWatch ownership", function (nested) {
    nested.beforeEach(async function () {
      await this.subject.join(this.room);
      await wait(50);

      const lkRoom = this.FakeLivekitRoom.instances[0];
      this.mic = createFakeRemotePublication("microphone", "audio");
      this.camera = createFakeRemotePublication("camera", "video");
      this.screen = createFakeRemotePublication("screen_share", "video");
      this.screenAudio = createFakeRemotePublication(
        "screen_share_audio",
        "audio"
      );
      lkRoom.remoteParticipants.set("2", {
        identity: "2",
        trackPublications: new Map([
          ["mic-sid", this.mic],
          ["camera-sid", this.camera],
          ["screen-sid", this.screen],
          ["screen-audio-sid", this.screenAudio],
        ]),
      });

      // Let the join-time watch bookkeeping finish before counting anything.
      await wait(20);
      this.stateBaseline = this.stateRequests.length;
      this.watchPosts = () =>
        this.stateRequests
          .slice(this.stateBaseline)
          .map((request) => request.watching);
      this.assertNotUnsubscribed = (assert, message) => {
        assert.false(
          this.camera.subscribedCalls.includes(false),
          `${message}: camera stays subscribed`
        );
        assert.false(
          this.screen.subscribedCalls.includes(false),
          `${message}: screen video stays subscribed`
        );
        assert.false(
          this.screenAudio.subscribedCalls.includes(false),
          `${message}: screen audio stays subscribed`
        );
        assert.deepEqual(
          this.mic.subscribedCalls,
          [],
          `${message}: microphone is never gated`
        );
      };
    });

    test("page to widget handoff with late page teardown keeps the subscription", async function (assert) {
      const releasePage = this.subject.acquireVideoWatch(1);
      await wait(20);
      assert.deepEqual(this.camera.subscribedCalls, [true], "page subscribes");
      assert.deepEqual(this.screenAudio.subscribedCalls, [true]);
      assert.deepEqual(this.watchPosts(), ["true"], "one watching POST");

      // The widget renders before the page tears down.
      const releaseWidget = this.subject.acquireVideoWatch(1);
      await wait(20);
      releasePage();
      await wait(20);

      assert.true(this.subject.isWatchingRoom(1), "still watching");
      assert.strictEqual(this.subject.watchingRoomId, 1);
      this.assertNotUnsubscribed(assert, "after late page teardown");
      assert.false(
        this.watchPosts().includes("false"),
        "no false watching POST while the widget owns the watch"
      );

      releaseWidget();
      await wait(20);

      assert.deepEqual(
        this.camera.subscribedCalls,
        [true, false],
        "the last release unsubscribes the camera"
      );
      assert.deepEqual(
        this.screenAudio.subscribedCalls,
        [true, false],
        "the last release unsubscribes screen audio"
      );
      assert.deepEqual(this.screen.subscribedCalls, [true, false]);
      assert.deepEqual(this.mic.subscribedCalls, [], "microphone unaffected");
      assert.strictEqual(this.watchPosts().at(-1), "false", "final POST");
      assert.strictEqual(this.subject.watchingRoomId, null);
    });

    test("widget to page handoff with late widget teardown keeps the subscription", async function (assert) {
      const releaseWidget = this.subject.acquireVideoWatch(1);
      await wait(20);
      const releasePage = this.subject.acquireVideoWatch(1);
      await wait(20);
      releaseWidget();
      await wait(20);

      assert.true(this.subject.isWatchingRoom(1));
      this.assertNotUnsubscribed(assert, "after late widget teardown");
      assert.false(this.watchPosts().includes("false"), "no false POST");

      releasePage();
      await wait(20);

      assert.deepEqual(this.camera.subscribedCalls, [true, false]);
      assert.deepEqual(this.screenAudio.subscribedCalls, [true, false]);
      assert.deepEqual(this.screen.subscribedCalls, [true, false]);
      assert.deepEqual(this.mic.subscribedCalls, []);
      assert.strictEqual(this.watchPosts().at(-1), "false");
    });

    test("release before acquire in the same turn coalesces to no change", async function (assert) {
      const releasePage = this.subject.acquireVideoWatch(1);
      await wait(20);
      const postsBefore = this.watchPosts().length;

      releasePage();
      const releaseWidget = this.subject.acquireVideoWatch(1);
      await wait(20);

      assert.strictEqual(
        this.watchPosts().length,
        postsBefore + 1,
        "only the coalesced watching=true update is sent"
      );
      assert.strictEqual(this.watchPosts().at(-1), "true");
      this.assertNotUnsubscribed(assert, "release-before-acquire");
      assert.true(this.subject.isWatchingRoom(1));

      releaseWidget();
      await wait(20);
      assert.false(this.camera.subscribedCalls.at(-1));
    });

    test("release functions are idempotent and cannot release another owner", async function (assert) {
      const releasePage = this.subject.acquireVideoWatch(1);
      const releaseWidget = this.subject.acquireVideoWatch(1);
      await wait(20);

      releasePage();
      releasePage();
      releasePage();
      await wait(20);

      assert.true(this.subject.isWatchingRoom(1), "widget still owns it");
      this.assertNotUnsubscribed(assert, "after repeated page release");
      assert.false(this.watchPosts().includes("false"));

      releaseWidget();
      releaseWidget();
      await wait(20);

      assert.deepEqual(this.camera.subscribedCalls, [true, false]);
      assert.strictEqual(
        this.watchPosts().filter((value) => value === "false").length,
        1,
        "exactly one false POST"
      );
    });

    test("a release in another room does not affect this room and falls back for watchingRoomId", async function (assert) {
      // Room 2 is not joined: its ownership bookkeeping must still be
      // independent and never touch room 1's SFU subscriptions.
      const releaseRoom1 = this.subject.acquireVideoWatch(1);
      await wait(20);
      const releaseRoom2 = this.subject.acquireVideoWatch(2);
      await wait(20);
      assert.strictEqual(this.subject.watchingRoomId, 2, "latest acquire");

      releaseRoom2();
      await wait(20);

      assert.true(this.subject.isWatchingRoom(1), "room 1 still watched");
      assert.false(this.subject.isWatchingRoom(2), "room 2 released");
      assert.strictEqual(
        this.subject.watchingRoomId,
        1,
        "watchingRoomId falls back to the remaining watched room"
      );
      this.assertNotUnsubscribed(assert, "after releasing room 2");
      assert.false(this.watchPosts().includes("false"), "no room 1 POST");

      releaseRoom1();
      await wait(20);

      assert.strictEqual(this.subject.watchingRoomId, null);
      assert.deepEqual(this.camera.subscribedCalls, [true, false]);
    });

    test("releasing the older room keeps watchingRoomId on the current one", async function (assert) {
      const releaseRoom1 = this.subject.acquireVideoWatch(1);
      this.subject.acquireVideoWatch(2);
      await wait(20);

      releaseRoom1();
      await wait(20);

      assert.strictEqual(this.subject.watchingRoomId, 2);
      assert.false(this.subject.isWatchingRoom(1));
      assert.false(
        this.camera.subscribedCalls.at(-1),
        "room 1 had its own last owner released"
      );
    });

    test("destroying the service cancels a pending watch update", async function (assert) {
      const release = this.subject.acquireVideoWatch(1);
      await wait(20);
      release();

      const subject = this.subject;
      this.subject = null;
      run(() => subject.destroy());
      const postsAfterDestroy = this.stateRequests.length;
      const cameraCallsAfterDestroy = [...this.camera.subscribedCalls];
      await wait(30);

      assert.strictEqual(
        this.stateRequests.length,
        postsAfterDestroy,
        "no watch POST is sent after destruction"
      );
      assert.deepEqual(
        this.camera.subscribedCalls,
        cameraCallsAfterDestroy,
        "no subscription change after destruction"
      );
    });
  });

  test("livekit join connects muted without a microphone, receives audio, and publishes on later unmute", async function (assert) {
    let allowMic = false;
    const rawTrack = createFakeTrack("late-lk-mic");
    const rawStream = createFakeStream("late-lk-raw", rawTrack);
    navigator.mediaDevices.getUserMedia = async () => {
      if (!allowMic) {
        throw new DOMException("Permission denied", "NotAllowedError");
      }
      return rawStream;
    };

    const muteRequests = [];
    pretender.post("/live/rooms/1/toggle_mute", (request) => {
      muteRequests.push(request.requestBody);
      return response(204, {});
    });

    await this.subject.join(this.room);

    assert.strictEqual(
      this.leaveRequests,
      0,
      "does not leave the LiveKit room when microphone permission is denied"
    );
    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connected",
      "connects to the LiveKit room muted"
    );
    assert.false(this.subject.audioEnabled, "starts muted");
    assert.strictEqual(
      this.toasts.defaults[0]?.data?.message,
      i18n("live.room.joined_without_mic_permission"),
      "shows the listen-only permission notice"
    );
    assert.strictEqual(this.toasts.errors.length, 0, "no error toast on join");
    assert.true(
      muteRequests.some((body) => body.includes("muted=true")),
      "broadcasts muted=true to the server"
    );

    const lkRoom = this.FakeLivekitRoom.instances[0];
    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      0,
      "publishes no microphone track while mic-less"
    );

    // Remote speaker audio still flows through the SFU.
    const remoteTrack = createFakeTrack("lk-peer-2-mic");
    lkRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      {
        kind: "audio",
        mediaStreamTrack: remoteTrack,
        mediaStream: createFakeStream("lk-peer-2-stream", remoteTrack),
      },
      { source: this.sdk.Track.Source.Microphone },
      { identity: "2" }
    );

    assert.true(
      this.subject
        .remoteStreamsFor(1)
        .some((stream) =>
          stream.getTracks().some((track) => track.id === "lk-peer-2-mic")
        ),
      "receives remote microphone audio from LiveKit while joined without a mic"
    );

    // Granting permission later and clicking unmute publishes without reconnecting.
    allowMic = true;
    muteRequests.length = 0;

    await this.subject.toggleMute();

    assert.strictEqual(
      this.FakeLivekitRoom.instances.length,
      1,
      "publishes on the existing LiveKit connection without reconnecting"
    );
    assert.strictEqual(
      lkRoom.localParticipant.published.length,
      1,
      "publishes the newly acquired microphone track"
    );
    assert.strictEqual(
      lkRoom.localParticipant.published[0].options.source,
      this.sdk.Track.Source.Microphone
    );
    assert.true(this.subject.audioEnabled, "unmutes locally");
    assert.true(
      muteRequests.some((body) => body.includes("muted=false")),
      "broadcasts muted=false to the server"
    );
  });

  test("livekit connect failure after mic denial does not show a joined-without-mic toast", async function (assert) {
    navigator.mediaDevices.getUserMedia = async () => {
      throw new DOMException("Permission denied", "NotAllowedError");
    };
    this.FakeLivekitRoom.connectErrors.push(new Error("SFU unreachable"));

    await this.subject.join(this.room);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "unwinds the failed LiveKit join"
    );
    assert.strictEqual(
      this.toasts.defaults.length,
      0,
      "does not claim the user joined muted when SFU connect failed"
    );
    assert.strictEqual(
      this.toasts.errors.length,
      1,
      "reports the LiveKit connection error"
    );
  });

  test("canToggleCamera stays false while LiveKit is connecting and enables once connected", async function (assert) {
    const queryStub = sinon.stub(navigator.permissions, "query").resolves({
      state: "granted",
      addEventListener() {},
      removeEventListener() {},
    });

    let resolveConnect;
    this.FakeLivekitRoom.prototype.connect = function (url, token) {
      this.connectCalls.push({ url, token });
      return new Promise((resolve) => {
        resolveConnect = resolve;
      });
    };

    const joinPromise = this.subject.join(this.room);
    await waitUntil(() => typeof resolveConnect === "function");
    await waitUntil(() => queryStub.calledOnce);
    await wait(0);

    assert.true(
      this.subject.hasActiveRoom,
      "sets activeRoomId while connecting"
    );
    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connecting",
      "reports room state as connecting until LiveKit finishes"
    );
    assert.true(
      this.subject.cameraPermissionGranted,
      "has resolved granted browser camera permission"
    );
    assert.false(
      this.subject.canToggleCamera,
      "keeps canToggleCamera false while LiveKit is still connecting"
    );

    resolveConnect();
    await joinPromise;

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connected",
      "transitions room state to connected after LiveKit finishes"
    );
    assert.true(
      this.subject.canToggleCamera,
      "enables canToggleCamera once connected"
    );
  });

  test("failed LiveKit join stops local video started while connecting", async function (assert) {
    sinon.stub(navigator.permissions, "query").resolves({
      state: "granted",
      addEventListener() {},
      removeEventListener() {},
    });

    let cameraStopped = false;
    const originalStop = this.cameraTrack.stop.bind(this.cameraTrack);
    this.cameraTrack.stop = () => {
      cameraStopped = true;
      originalStop();
    };

    let rejectConnect;
    this.FakeLivekitRoom.prototype.connect = function (url, token) {
      this.connectCalls.push({ url, token });
      return new Promise((_, reject) => {
        rejectConnect = reject;
      });
    };

    const joinPromise = this.subject.join(this.room);
    await waitUntil(() => typeof rejectConnect === "function");

    await this.subject.toggleCamera();
    assert.strictEqual(
      this.subject.localVideoKind,
      "camera",
      "activates the camera while connecting"
    );

    rejectConnect(new Error("SFU unreachable"));
    await joinPromise;

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "unwinds the failed LiveKit join"
    );
    assert.false(
      this.subject.hasActiveRoom,
      "clears the active room after join failure"
    );
    assert.strictEqual(
      this.subject.localVideoKind,
      null,
      "clears localVideoKind on join failure"
    );
    assert.true(cameraStopped, "stops the local camera track on join failure");
    assert.false(
      this.subject.canToggleCamera,
      "leaves canToggleCamera false after join failure"
    );
  });

  test("startObsIngress and stopObsIngress manage credentials, mutual exclusion, and cleanup", async function (assert) {
    this.siteSettings.live_livekit_ingress_enabled = true;
    this.room.ingress_allowed = true;

    const requests = [];
    pretender.post("/live/rooms/1/ingress", (request) => {
      requests.push({ method: "POST", body: request.requestBody });
      return response({
        ingress: {
          ingress_id: "IN_1",
          protocol: "whip",
          url: "https://whip.example.com/w",
          stream_key: "sk_test",
          transcoding: false,
        },
      });
    });
    pretender.delete("/live/rooms/1/ingress", (request) => {
      requests.push({ method: "DELETE", body: request.requestBody });
      return response(204, {});
    });

    await this.subject.join(this.room);
    assert.true(this.subject.canUseObsIngress(1), "allows OBS in LiveKit room");

    await this.subject.startObsIngress(1);
    assert.true(this.subject.isObsActiveIn(1), "marks OBS active");
    assert.strictEqual(this.subject.obsIngress.streamKey, "sk_test");

    await this.subject.stopObsIngress(1);
    assert.false(this.subject.isObsActiveIn(1), "clears OBS on stop");
    assert.deepEqual(
      requests.map((entry) => entry.method),
      ["POST", "DELETE"]
    );
  });

  test("remote OBS audio routes to screen audio and disconnecting OBS preserves browser mic", async function (assert) {
    await this.subject.join(this.room);
    this.subject.setWatching(1, true);
    const livekitRoom = this.FakeLivekitRoom.instances[0];

    const micTrack = createFakeTrack("peer-mic", "audio");
    const obsAudioTrack = createFakeTrack("peer-obs-audio", "audio");
    const obsVideoTrack = createFakeTrack("peer-obs-video", "video");
    const peerParticipant = { identity: "2" };
    const obsParticipant = { identity: "obs:2", trackPublications: new Map() };

    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: micTrack },
      { source: this.sdk.Track.Source.Microphone },
      peerParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: obsAudioTrack },
      { source: this.sdk.Track.Source.Microphone },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: obsVideoTrack },
      { source: this.sdk.Track.Source.Camera, setVideoQuality() {} },
      obsParticipant
    );

    assert.strictEqual(
      this.subject.remoteScreenAudioStreams.length,
      1,
      "routes remote OBS audio to remoteScreenAudioStreams"
    );
    assert.strictEqual(
      this.subject.remoteScreenStreamFor(1, 2).getVideoTracks().length,
      1,
      "adds remote OBS video to participant screen stream"
    );

    livekitRoom.emit(
      this.sdk.RoomEvent.ParticipantDisconnected,
      obsParticipant
    );

    assert.strictEqual(
      this.subject.remoteScreenAudioStreams.length,
      0,
      "removes OBS screen audio on disconnect"
    );
    assert.strictEqual(
      this.subject.remoteScreenStreamFor(1, 2),
      null,
      "removes OBS video on disconnect"
    );
    assert.strictEqual(
      this.subject.remoteStreamFor(1, 2).getAudioTracks().length,
      1,
      "preserves the user's browser microphone stream"
    );
  });

  test("self OBS triggers state sync without webhooks and exposes local preview stream", async function (assert) {
    const stateBodies = [];
    pretender.post("/live/rooms/1/state", (request) => {
      stateBodies.push(request.requestBody);
      return response(204, {});
    });

    await this.subject.join(this.room);
    this.subject.setWatching(1, true);
    const livekitRoom = this.FakeLivekitRoom.instances[0];
    const selfId = this.currentUser.id;
    const selfObs = { identity: `obs:${selfId}`, trackPublications: new Map() };
    const obsVideoTrack = createFakeTrack("self-obs-video", "video");

    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: obsVideoTrack },
      { source: this.sdk.Track.Source.Camera, setVideoQuality() {} },
      selfObs
    );

    assert.notStrictEqual(
      this.subject.localObsVideoStream,
      null,
      "exposes localObsVideoStream for self preview"
    );
    assert.true(
      stateBodies.some((body) => body.includes("screen=true")),
      "posts screen=true to state endpoint"
    );

    livekitRoom.emit(this.sdk.RoomEvent.ParticipantDisconnected, selfObs);
    assert.strictEqual(
      this.subject.localObsVideoStream,
      null,
      "clears localObsVideoStream on disconnect"
    );
    assert.true(
      stateBodies.some((body) => body.includes("screen=false")),
      "posts screen=false to state endpoint"
    );
  });

  test("stopObsIngress retains obsIngress when DELETE returns 422", async function (assert) {
    pretender.post("/live/rooms/1/ingress", () =>
      response({
        ingress: {
          ingress_id: "IN_1",
          protocol: "whip",
          url: "https://whip.example.com/w",
          stream_key: "sk_secret",
          transcoding: false,
        },
      })
    );
    pretender.delete("/live/rooms/1/ingress", () =>
      response(422, {
        errors: [
          "Could not stop the OBS stream on the server. Stop streaming directly in OBS Studio to disconnect immediately.",
        ],
      })
    );

    await this.subject.join(this.room);
    await this.subject.startObsIngress(1);

    await assert.rejects(this.subject.stopObsIngress(1));
    assert.strictEqual(
      this.subject.obsIngress?.ingressId,
      "IN_1",
      "retains obsIngress after failed stop"
    );
  });

  test("switching from OBS to browser screen share preserves replacement browser tracks on OBS disconnect", async function (assert) {
    await this.subject.join(this.room);
    this.subject.setWatching(1, true);
    const livekitRoom = this.FakeLivekitRoom.instances[0];
    const peerParticipant = { identity: "2" };
    const obsParticipant = { identity: "obs:2", trackPublications: new Map() };
    const micTrack = createFakeTrack("peer-mic", "audio");
    const obsAudioTrack = createFakeTrack("obs-audio", "audio");
    const obsVideoTrack = createFakeTrack("obs-video", "video");
    const browserVideoTrack = createFakeTrack("browser-screen-video", "video");
    const browserAudioTrack = createFakeTrack("browser-screen-audio", "audio");

    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: micTrack },
      { source: this.sdk.Track.Source.Microphone },
      peerParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: obsAudioTrack },
      { source: this.sdk.Track.Source.Microphone },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: obsVideoTrack },
      { source: this.sdk.Track.Source.Camera, setVideoQuality() {} },
      obsParticipant
    );

    // Browser publishes replacement tracks before OBS finishes tearing down.
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: browserVideoTrack },
      { source: this.sdk.Track.Source.ScreenShare, setVideoQuality() {} },
      peerParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: browserAudioTrack },
      { source: this.sdk.Track.Source.ScreenShareAudio },
      peerParticipant
    );

    livekitRoom.emit(
      this.sdk.RoomEvent.TrackUnsubscribed,
      { kind: "audio", mediaStreamTrack: obsAudioTrack },
      { source: this.sdk.Track.Source.Microphone },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackUnsubscribed,
      { kind: "video", mediaStreamTrack: obsVideoTrack },
      { source: this.sdk.Track.Source.Camera },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.ParticipantDisconnected,
      obsParticipant
    );

    assert.deepEqual(
      this.subject.remoteScreenStreamFor(1, 2).getVideoTracks(),
      [browserVideoTrack],
      "keeps replacement browser screen video"
    );
    assert.deepEqual(
      this.subject.remoteScreenAudioStreams.flatMap((s) => s.getTracks()),
      [browserAudioTrack],
      "keeps replacement browser screen audio"
    );
    assert.deepEqual(
      this.subject.remoteStreamFor(1, 2).getAudioTracks(),
      [micTrack],
      "keeps browser microphone audio"
    );

    // When the replacement browser share has video only, OBS screen audio is still removed.
    const obsAudioTrack2 = createFakeTrack("obs-audio-2", "audio");
    const obsVideoTrack2 = createFakeTrack("obs-video-2", "video");
    const browserVideoOnlyTrack = createFakeTrack(
      "browser-video-only",
      "video"
    );

    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "audio", mediaStreamTrack: obsAudioTrack2 },
      { source: this.sdk.Track.Source.Microphone },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: obsVideoTrack2 },
      { source: this.sdk.Track.Source.Camera, setVideoQuality() {} },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackSubscribed,
      { kind: "video", mediaStreamTrack: browserVideoOnlyTrack },
      { source: this.sdk.Track.Source.ScreenShare, setVideoQuality() {} },
      peerParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.TrackUnsubscribed,
      { kind: "audio", mediaStreamTrack: obsAudioTrack2 },
      { source: this.sdk.Track.Source.Microphone },
      obsParticipant
    );
    livekitRoom.emit(
      this.sdk.RoomEvent.ParticipantDisconnected,
      obsParticipant
    );

    assert.deepEqual(
      this.subject.remoteScreenStreamFor(1, 2).getVideoTracks(),
      [browserVideoOnlyTrack],
      "keeps video-only replacement browser screen share"
    );
    assert.strictEqual(
      this.subject.remoteScreenAudioStreams.length,
      0,
      "removes departing OBS screen audio when browser did not replace it"
    );
    assert.deepEqual(
      this.subject.remoteStreamFor(1, 2).getAudioTracks(),
      [micTrack],
      "keeps browser microphone audio"
    );
  });

  test("publishes and receives camera and screen share simultaneously on LiveKit", async function (assert) {
    const camTrack = createFakeTrack("lk-cam", "video");
    const screenTrack = createFakeTrack("lk-screen", "video");
    const screenAudioTrack = createFakeTrack("lk-screen-audio", "audio");

    const originalGetUserMedia = navigator.mediaDevices.getUserMedia;
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video
        ? {
            id: "cam-stream",
            getTracks: () => [camTrack],
            getVideoTracks: () => [camTrack],
            getAudioTracks: () => [],
          }
        : originalGetUserMedia(constraints);
    navigator.mediaDevices.getDisplayMedia = async () => ({
      id: "screen-stream",
      getTracks: () => [screenTrack, screenAudioTrack],
      getVideoTracks: () => [screenTrack],
      getAudioTracks: () => [screenAudioTrack],
    });

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      const livekitRoom = this.FakeLivekitRoom.instances[0];

      await this.subject.toggleCamera();
      await this.subject.toggleScreenShare();

      assert.true(this.subject.localCameraActive, "camera stays active");
      assert.true(this.subject.localScreenActive, "screen share is active");

      const publishedSources = livekitRoom.localParticipant.published.map(
        (entry) => entry.options?.source
      );
      assert.true(
        publishedSources.includes(this.sdk.Track.Source.Camera),
        "published camera source"
      );
      assert.true(
        publishedSources.includes(this.sdk.Track.Source.ScreenShare),
        "published screen share source simultaneously"
      );
      assert.true(
        publishedSources.includes(this.sdk.Track.Source.ScreenShareAudio),
        "published screen audio source"
      );

      await this.subject.toggleScreenShare();
      assert.true(
        this.subject.localCameraActive,
        "stopping screen share keeps camera active"
      );
      assert.false(this.subject.localScreenActive, "screen share stopped");
      assert.deepEqual(
        livekitRoom.localParticipant.published.map((entry) => entry.source),
        [this.sdk.Track.Source.Microphone, this.sdk.Track.Source.Camera],
        "keeps only microphone and camera published after screen share stops"
      );

      // Remote peer sending both camera and screen share simultaneously:
      const peer = { identity: "2" };
      const remoteCam = createFakeTrack("remote-cam", "video");
      const remoteScreen = createFakeTrack("remote-screen", "video");
      livekitRoom.emit(
        this.sdk.RoomEvent.TrackSubscribed,
        { kind: "video", mediaStreamTrack: remoteCam },
        { source: this.sdk.Track.Source.Camera, setVideoQuality() {} },
        peer
      );
      livekitRoom.emit(
        this.sdk.RoomEvent.TrackSubscribed,
        { kind: "video", mediaStreamTrack: remoteScreen },
        { source: this.sdk.Track.Source.ScreenShare, setVideoQuality() {} },
        peer
      );

      assert.deepEqual(
        this.subject.remoteStreamFor(1, 2).getVideoTracks(),
        [remoteCam],
        "stores remote camera in remoteStreamFor"
      );
      assert.deepEqual(
        this.subject.remoteScreenStreamFor(1, 2).getVideoTracks(),
        [remoteScreen],
        "stores remote screen share in remoteScreenStreamFor"
      );

      livekitRoom.emit(
        this.sdk.RoomEvent.TrackUnsubscribed,
        { kind: "video", mediaStreamTrack: remoteScreen },
        { source: this.sdk.Track.Source.ScreenShare },
        peer
      );
      assert.strictEqual(
        this.subject.remoteScreenStreamFor(1, 2),
        null,
        "clears screen stream when screen share unsubscribes"
      );
      assert.deepEqual(
        this.subject.remoteStreamFor(1, 2).getVideoTracks(),
        [remoteCam],
        "keeps remote camera stream intact when screen share unsubscribes"
      );
    } finally {
      navigator.mediaDevices.getUserMedia = originalGetUserMedia;
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
    }
  });
});
