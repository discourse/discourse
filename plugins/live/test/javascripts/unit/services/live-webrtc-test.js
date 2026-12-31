import Service from "@ember/service";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import Site from "discourse/models/site";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import { logIn } from "discourse/tests/helpers/qunit-helpers";
import { i18n } from "discourse-i18n";
import { setPeerTimingForTesting } from "discourse/plugins/live/discourse/lib/live/peer-manager";

// Park the service's wall-clock timers far outside any test's window so a
// CPU-starved run can't have a fallback offer, peer restart, or stuck-"new"
// rescue fire mid-test (QUnit shuffles test order every run, so an unexpected
// firing poisons whichever test happens to be running). Tests that exercise
// one of these timers override just that delay with something small enough to
// await deterministically.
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

class ToastsStub extends Service {
  defaults = [];
  errors = [];

  error(options) {
    this.errors.push(options);
  }

  success() {}

  default(options) {
    this.defaults.push(options);
  }
}

class FakeRTCPeerConnection {
  static created = 0;
  static instances = [];

  signalingState = "stable";
  connectionState = "new";
  iceConnectionState = "new";
  iceGatheringState = "new";
  localDescription = null;
  remoteDescription = null;
  senders = [];
  transceivers = [];

  addedCandidates = [];

  constructor() {
    FakeRTCPeerConnection.created++;
    FakeRTCPeerConnection.instances.push(this);
  }

  createDataChannel() {
    this.fileChannel = { readyState: "open", close() {} };
    return this.fileChannel;
  }

  addTrack(track) {
    const sender = {
      track,
      replaceCalls: [],
      async replaceTrack(newTrack) {
        this.track = newTrack;
        this.replaceCalls.push(newTrack);
      },
    };

    this.senders.push(sender);
    return sender;
  }

  addTransceiver(kind, options) {
    const receiverTrack = {
      id: `${kind}-receiver-${this.transceivers.length + 1}`,
      kind,
    };
    const sender = {
      track: null,
      replaceCalls: [],
      async replaceTrack(newTrack) {
        this.track = newTrack;
        this.replaceCalls.push(newTrack);
      },
      getParameters() {
        return { encodings: [{}] };
      },
      async setParameters() {},
    };

    const transceiver = {
      direction: options?.direction ?? "sendrecv",
      sender,
      receiver: { track: receiverTrack },
    };

    this.transceivers.push(transceiver);
    this.senders.push(sender);
    return transceiver;
  }

  getTransceivers() {
    return this.transceivers;
  }

  getSenders() {
    return this.senders;
  }

  async createOffer() {
    return { type: "offer", sdp: "fake-offer" };
  }

  async createAnswer() {
    return { type: "answer", sdp: "fake-answer" };
  }

  async setLocalDescription(description) {
    this.localDescription = description;

    if (description?.type === "offer") {
      this.signalingState = "have-local-offer";
    } else if (
      description?.type === "answer" ||
      description?.type === "rollback"
    ) {
      this.signalingState = "stable";
    }
  }

  async setRemoteDescription(description) {
    this.remoteDescription = description;

    if (description?.type === "offer") {
      this.signalingState = "have-remote-offer";
    } else if (description?.type === "answer") {
      this.signalingState = "stable";
    }
  }

  async addIceCandidate(candidate) {
    this.addedCandidates.push(candidate);
  }

  close() {
    this.connectionState = "closed";
  }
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

function signalPayloadFrom(request) {
  const params = new URLSearchParams(request.requestBody);

  return {
    recipientId: Number(params.get("payload[recipient_id]")),
    type: params.get("payload[type]"),
    sdp: params.get("payload[sdp]"),
  };
}

// Flattens a signal POST into individual { recipientId, type, sdp } entries,
// tolerating the three payload shapes the signaling layer emits: a single
// event, a single recipient with multiple coalesced events, and multiple
// recipients. Use when signals to the same peer may land in one HTTP batch.
function signalsFrom(request) {
  const params = new URLSearchParams(request.requestBody);
  const get = (key) => params.get(key);

  if (get("payload[messages][0][recipient_id]")) {
    const signals = [];
    for (let m = 0; get(`payload[messages][${m}][recipient_id]`); m++) {
      const recipientId = Number(get(`payload[messages][${m}][recipient_id]`));
      for (let e = 0; get(`payload[messages][${m}][events][${e}][type]`); e++) {
        signals.push({
          recipientId,
          type: get(`payload[messages][${m}][events][${e}][type]`),
          sdp: get(`payload[messages][${m}][events][${e}][sdp]`),
        });
      }
    }
    return signals;
  }

  const recipientId = Number(get("payload[recipient_id]"));

  if (get("payload[events][0][type]")) {
    const signals = [];
    for (let e = 0; get(`payload[events][${e}][type]`); e++) {
      signals.push({
        recipientId,
        type: get(`payload[events][${e}][type]`),
        sdp: get(`payload[events][${e}][sdp]`),
      });
    }
    return signals;
  }

  return [
    { recipientId, type: get("payload[type]"), sdp: get("payload[sdp]") },
  ];
}

function deferred() {
  let resolve;
  let reject;

  const promise = new Promise((resolvePromise, rejectPromise) => {
    resolve = resolvePromise;
    reject = rejectPromise;
  });

  return { promise, resolve, reject };
}

function createFakeTrack(id, kind = "audio") {
  return {
    id,
    kind,
    enabled: true,
    stop() {},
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

function installFakeAudioEnvironment({ rawStream, processedStream }) {
  const sourceStreams = [];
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

    createMediaStreamSource(stream) {
      sourceStreams.push(stream);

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
    sourceStreams,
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

module("Live | Unit | Service | live-webrtc", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    setPeerTimingForTesting(SAFE_PEER_TIMING);
    this.currentUser = logIn(this.owner);
    this.keyValueStore = this.owner.lookup("service:key-value-store");
    this.cameraPreferenceKey = `voice-camera-enabled-${this.currentUser.id}`;
    this.keyValueStore.remove(this.cameraPreferenceKey);
    localStorage.removeItem("live_keep_camera_while_screen_sharing");
    this.siteSettings = this.owner.lookup("service:site-settings");
    this.siteSettings.live_auto_status_enabled = true;
    localStorage.removeItem("voice:noise-suppression");
    localStorage.removeItem("voice:noise-suppression-mode");
    localStorage.removeItem("live_keep_camera_while_screen_sharing");

    this.owner.unregister("service:live-rooms");
    this.owner.register("service:live-rooms", LiveRoomsStub);
    this.owner.unregister("service:toasts");
    this.owner.register("service:toasts", ToastsStub);

    this.rooms = this.owner.lookup("service:live-rooms");
    this.room = {
      id: 1,
      name: "Stage",
      room_type: "stage",
      membership: { role_name: "listener" },
      active_participants: [
        { id: this.currentUser.id, role: "listener" },
        { id: 2, role: "speaker" },
      ],
    };
    this.rooms.seedRoom(this.room);

    pretender.post("/live/rooms/1/join", () =>
      response({
        participant_session_id: "session-abc",
        room: JSON.parse(JSON.stringify(this.room)),
      })
    );
    pretender.post("/live/rooms/1/signal", () => response({}));
    pretender.post("/live/rooms/1/toggle_mute", () => response({}));
    pretender.delete("/live/rooms/1/leave", () => response({}));

    this.originalRTCPeerConnection = globalThis.RTCPeerConnection;
    this.originalRTCIceCandidate = globalThis.RTCIceCandidate;
    this.originalRTCSessionDescription = globalThis.RTCSessionDescription;
    this.originalMediaStream = globalThis.MediaStream;

    FakeRTCPeerConnection.created = 0;
    FakeRTCPeerConnection.instances = [];
    globalThis.RTCPeerConnection = FakeRTCPeerConnection;
    globalThis.MediaStream = class {
      static counter = 0;

      constructor(tracks = []) {
        this.id = `fake-media-stream-${++globalThis.MediaStream.counter}`;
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
    globalThis.RTCIceCandidate = class {
      constructor(candidate) {
        Object.assign(this, candidate);
      }
    };
    globalThis.RTCSessionDescription = class {
      constructor(description) {
        Object.assign(this, description);
      }
    };

    this.subject = this.owner.lookup("service:live-webrtc");
  });

  hooks.afterEach(function () {
    this.subject?.leave({ id: 1 }, { keepLocalStream: true });
    this.subject.site.live_file_transfers_available = false;
    this.keyValueStore.remove(this.cameraPreferenceKey);

    setPeerTimingForTesting(null);
    globalThis.RTCPeerConnection = this.originalRTCPeerConnection;
    globalThis.RTCIceCandidate = this.originalRTCIceCandidate;
    globalThis.RTCSessionDescription = this.originalRTCSessionDescription;
    globalThis.MediaStream = this.originalMediaStream;
  });

  test("counts only present members toward the video publisher cap", function (assert) {
    this.room.active_participants = [
      { id: 1, is_video_on: true },
      { id: 2, is_screen_sharing: true, reconnecting: true },
      { id: 3 },
    ];

    assert.strictEqual(this.subject.videoPublisherCount(this.room.id), 1);
  });

  test("notifies call participants when the private chat is disconnected", async function (assert) {
    await this.subject.join(this.room);
    const toasts = this.owner.lookup("service:toasts");

    this.rooms.emit(this.room.id, { type: "chat_disabled" });
    await waitUntil(() => toasts.defaults.length === 1);

    assert.strictEqual(
      toasts.defaults[0].data.message,
      i18n("live.chat.disabled_for_group_call"),
      "explains why chat disappeared and that DMs remain private"
    );

    this.subject.leave(this.room, { keepLocalStream: true });
    this.rooms.emit(this.room.id, { type: "chat_disabled" });
    await wait(0);

    assert.strictEqual(
      toasts.defaults.length,
      1,
      "participants who have left the call receive no further notice"
    );
  });

  test("a quick rejoin survives the previous leave's deferred teardown", async function (assert) {
    await this.subject.join(this.room);
    this.subject.leave(this.room);
    await this.subject.join(this.room);
    await wait(600);

    const toasts = this.owner.lookup("service:toasts");
    this.rooms.emit(this.room.id, { type: "chat_disabled" });
    await waitUntil(() => toasts.defaults.length === 1).catch(() => {});
    assert.strictEqual(toasts.defaults.length, 1, "keeps the room handler");
  });

  test("file transfer size follows the current site setting in binary MiB", function (assert) {
    this.subject.siteSettings.live_file_transfer_max_size_mb = 256;
    assert.strictEqual(
      this.subject.maxFileTransferSize,
      256 * 1024 * 1024,
      "custom maximum is in bytes"
    );
    this.subject.siteSettings.live_file_transfer_max_size_mb = 1;
    assert.strictEqual(
      this.subject.maxFileTransferSize,
      1024 * 1024,
      "getter is not a cached startup value"
    );
    this.subject.siteSettings.live_file_transfer_max_size_mb = NaN;
    assert.strictEqual(
      this.subject.maxFileTransferSize,
      100 * 1024 * 1024,
      "invalid settings use the safe default"
    );
  });

  test("file transfer API requires enabled setting, active room and remote participant", async function (assert) {
    this.subject.site.live_file_transfers_available = false;
    assert.false(this.subject.canSendFile(1, 2));
    assert.throws(() => this.subject.sendFile(1, 2, new File(["x"], "x.txt")));
    this.subject.site.live_file_transfers_available = true;
    assert.false(this.subject.canSendFile(1, 2), "not joined");
    await this.subject.join(this.room);
    assert.false(this.subject.canSendFile(1, this.currentUser.id), "not self");
    assert.false(
      this.subject.canSendFile(1, 9999),
      "not an active participant"
    );
    assert.false(
      this.subject.canSendFile(1, 2),
      "recipient cannot initiate without permission"
    );
    this.currentUser.live_can_send_files = true;
    assert.true(
      this.subject.canSendFile(1, 2),
      "recipient need not have sender permission"
    );
    const self = this.rooms
      .roomById(1)
      .active_participants.find((user) => user.id === this.currentUser.id);
    self.can_send_files = false;
    assert.false(
      this.subject.canSendFile(1, 2),
      "a later roster revokes a stale page-load permission"
    );
    self.can_send_files = true;
    const id = this.subject.sendFile(1, 2, new File(["x"], "x.txt"));
    assert.strictEqual(
      this.subject.fileTransfers[0].status,
      "failed",
      "fake channel cannot send"
    );
    this.subject.dismissFileTransfer(id);
    assert.deepEqual(this.subject.fileTransfers, []);
    this.subject.leave(this.room, { keepLocalStream: true });
    assert.false(this.subject.canSendFile(1, 2));
  });

  test("incoming files require attested sender permission, not recipient group membership", async function (assert) {
    this.subject.site.live_file_transfers_available = true;
    this.currentUser.live_can_send_files = false;
    await this.subject.join(this.room);
    assert.false(
      this.subject.canReceiveFile(1, 2),
      "missing attestation fails closed"
    );
    const peer = this.rooms
      .roomById(1)
      .active_participants.find((user) => user.id === 2);
    peer.can_send_files = true;
    assert.true(
      this.subject.canReceiveFile(1, 2),
      "non-sender recipient may receive"
    );
    assert.false(this.subject.canSendFile(1, 2));
    peer.can_send_files = false;
    assert.false(
      this.subject.canReceiveFile(1, 2),
      "unprivileged sender rejected"
    );
    peer.can_send_files = true;
    this.subject.site.live_file_transfers_available = false;
    assert.false(
      this.subject.canReceiveFile(1, 2),
      "empty setting disables incoming too"
    );
    this.currentUser.live_can_send_files = true;
    assert.false(
      this.subject.canSendFile(1, 2),
      "empty setting disables outgoing too"
    );
    this.subject.site.live_file_transfers_available = true;
    this.subject.leave(this.room, { keepLocalStream: true });
    assert.false(this.subject.canReceiveFile(1, 2), "must remain joined");
  });

  test("the real transfer manager rechecks sender permission before sending accepted bytes", async function (assert) {
    this.subject.site.live_file_transfers_available = true;
    this.currentUser.live_can_send_files = true;
    await this.subject.join(this.room);
    const channel = FakeRTCPeerConnection.instances.find(
      (pc) => pc.fileChannel
    )?.fileChannel;
    const sent = [];
    channel.send = (data) => sent.push(data);
    const id = this.subject.sendFile(1, 2, new File(["secret"], "test.txt"));
    this.currentUser.live_can_send_files = false;
    channel.onmessage({ data: JSON.stringify({ type: "accept", id }) });
    await waitUntil(() => this.subject.fileTransfers[0].status === "cancelled");
    assert.true(
      sent.every((data) => typeof data === "string"),
      "revoked sender never transmits file bytes"
    );
  });

  test("file types follow the sender's authorized extensions on both ends", async function (assert) {
    const settings = this.subject.siteSettings;
    const original = {
      authorized_extensions: settings.authorized_extensions,
      authorized_extensions_for_staff: settings.authorized_extensions_for_staff,
    };
    const { admin, moderator } = this.currentUser;
    const setStaff = (staff) =>
      this.currentUser.setProperties({ admin: staff, moderator: false });
    settings.authorized_extensions = "txt";
    settings.authorized_extensions_for_staff = "zip";
    try {
      this.subject.site.live_file_transfers_available = true;
      this.currentUser.live_can_send_files = true;
      setStaff(false);
      assert.true(this.subject.canSendFileType("notes.txt"));
      assert.false(this.subject.canSendFileType("archive.zip"));
      setStaff(true);
      assert.true(
        this.subject.canSendFileType("archive.zip"),
        "staff may send staff extensions"
      );
      setStaff(false);

      await this.subject.join(this.room);
      const channel = FakeRTCPeerConnection.instances.find(
        (pc) => pc.fileChannel
      )?.fileChannel;
      channel.send = () => {};
      const peer = this.rooms
        .roomById(1)
        .active_participants.find((user) => user.id === 2);
      peer.can_send_files = true;
      const offer = (id) =>
        channel.onmessage({
          data: JSON.stringify({
            type: "offer",
            id,
            name: "a.zip",
            size: 1,
            chunkSize: 65500,
          }),
        });

      offer("55555555-5555-4555-8555-555555555555");
      assert.deepEqual(
        this.subject.fileTransfers,
        [],
        "non-staff sender cannot offer staff extensions"
      );
      peer.can_send_staff_file_types = true;
      offer("66666666-6666-4666-8666-666666666666");
      assert.strictEqual(
        this.subject.fileTransfers[0]?.status,
        "pending",
        "a non-staff recipient accepts staff extensions from staff senders"
      );
    } finally {
      Object.assign(settings, original);
      this.currentUser.setProperties({ admin, moderator });
    }
  });

  test("hides file sending when no extensions are authorized", async function (assert) {
    const settings = this.subject.siteSettings;
    const original = {
      authorized_extensions: settings.authorized_extensions,
      authorized_extensions_for_staff: settings.authorized_extensions_for_staff,
    };
    try {
      this.subject.site.live_file_transfers_available = true;
      this.currentUser.live_can_send_files = true;
      await this.subject.join(this.room);
      assert.true(this.subject.canSendFile(1, 2));
      settings.authorized_extensions = "";
      settings.authorized_extensions_for_staff = "";
      assert.false(this.subject.canSendFile(1, 2));
    } finally {
      Object.assign(settings, original);
    }
  });

  test("the real transfer manager rejects unprivileged incoming offers but allows non-sender recipients", async function (assert) {
    this.subject.site.live_file_transfers_available = true;
    this.currentUser.live_can_send_files = false;
    await this.subject.join(this.room);
    const channel = FakeRTCPeerConnection.instances.find(
      (pc) => pc.fileChannel
    )?.fileChannel;
    assert.true(!!channel?.onmessage, "real manager owns the RTC channel");
    // Permit protocol rejects without changing the existing fake-channel send failure tests.
    channel.send = () => {};
    const offer = (id) =>
      channel.onmessage({
        data: JSON.stringify({
          type: "offer",
          id,
          name: "test.txt",
          size: 1,
          chunkSize: 65500,
        }),
      });
    offer("11111111-1111-4111-8111-111111111111");
    assert.deepEqual(
      this.subject.fileTransfers,
      [],
      "missing sender attestation rejects offer"
    );
    const peer = this.rooms
      .roomById(1)
      .active_participants.find((user) => user.id === 2);
    peer.can_send_files = true;
    offer("22222222-2222-4222-8222-222222222222");
    assert.strictEqual(
      this.subject.fileTransfers[0]?.status,
      "pending",
      "recipient outside sender groups may receive"
    );
    this.subject.rejectFileTransfer(this.subject.fileTransfers[0].id);
    this.subject.dismissFileTransfer(this.subject.fileTransfers[0].id);
    peer.can_send_files = false;
    offer("33333333-3333-4333-8333-333333333333");
    assert.deepEqual(
      this.subject.fileTransfers,
      [],
      "explicitly unauthorized sender rejected"
    );
    peer.can_send_files = true;
    this.subject.site.live_file_transfers_available = false;
    offer("44444444-4444-4444-8444-444444444444");
    assert.deepEqual(
      this.subject.fileTransfers,
      [],
      "empty groups disables incoming at manager boundary"
    );
  });

  test("ICE configuration defaults to no servers and policy 'all' before any join", function (assert) {
    assert.deepEqual(this.subject.iceServers, []);
    assert.strictEqual(this.subject.iceTransportPolicy, "all");
  });

  test("ICE configuration comes from the join response", async function (assert) {
    const servers = [
      { urls: "stun:stun.example.com:3478" },
      {
        urls: "turn:turn.example.com:3478",
        username: "1750000000:1",
        credential: "hmac-credential",
      },
    ];

    pretender.post("/live/rooms/1/join", () =>
      response({
        room: JSON.parse(JSON.stringify(this.room)),
        ice: { servers, transport_policy: "relay" },
      })
    );

    await this.subject.join(this.room);

    assert.deepEqual(this.subject.iceServers, servers);
    assert.strictEqual(this.subject.iceTransportPolicy, "relay");
  });

  test("join subscribes to signals from the position the server returned", async function (assert) {
    pretender.post("/live/rooms/1/join", () =>
      response({
        participant_session_id: "session-abc",
        signal_message_bus_last_id: 7,
        room: JSON.parse(JSON.stringify(this.room)),
      })
    );

    await this.subject.join(this.room);

    assert.deepEqual(this.rooms.signalSubscriptions, [
      { roomId: 1, lastId: 7 },
    ]);
  });

  test("ICE configuration survives a join response without an ice payload", async function (assert) {
    const servers = [{ urls: "stun:stun.example.com:3478" }];

    pretender.post("/live/rooms/1/join", () =>
      response({
        room: JSON.parse(JSON.stringify(this.room)),
        ice: { servers, transport_policy: "all" },
      })
    );

    await this.subject.join(this.room);
    this.subject.leave(this.room, { keepLocalStream: true });

    pretender.post("/live/rooms/1/join", () =>
      response({ room: JSON.parse(JSON.stringify(this.room)) })
    );

    await this.subject.join(this.room);

    assert.deepEqual(this.subject.iceServers, servers);
    assert.strictEqual(this.subject.iceTransportPolicy, "all");
  });

  test("ignores stale signals after a participant has left the room", async function (assert) {
    await this.subject.join(this.room);
    await wait(50);

    assert.strictEqual(
      FakeRTCPeerConnection.created,
      1,
      "creates the initial peer for the active speaker"
    );

    this.rooms.emit(1, {
      type: "participants",
      participants: [{ id: this.currentUser.id, role: "listener" }],
    });
    await wait(10);

    this.rooms.emit(1, {
      type: "signal",
      sender_id: 2,
      data: {
        type: "candidate",
        candidate: {
          candidate: "candidate:1 1 UDP 2122252543 127.0.0.1 3478 typ host",
          sdpMid: "0",
          sdpMLineIndex: 0,
        },
      },
    });
    await wait(10);

    assert.strictEqual(
      FakeRTCPeerConnection.created,
      1,
      "does not recreate a peer from a delayed signal after the participant left"
    );
  });

  test("leave cancels a pending join before the late response can activate the room", async function (assert) {
    assert.timeout(2000);

    const joinResponse = deferred();

    pretender.post("/live/rooms/1/join", () =>
      joinResponse.promise.then(() =>
        response({
          room: JSON.parse(JSON.stringify(this.room)),
        })
      )
    );

    const join = this.subject.join(this.room);
    await wait(10);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "connecting",
      "marks the room as connecting while the join is pending"
    );

    this.subject.leave({ id: 1 }, { keepLocalStream: true });

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "returns to idle immediately after leaving"
    );

    joinResponse.resolve();
    await join;
    await wait(10);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "keeps the room idle after the late join response arrives"
    );
    assert.strictEqual(
      FakeRTCPeerConnection.created,
      0,
      "does not create peers for a canceled join"
    );
  });

  test("join uses the latest participant list when more users join during connect", async function (assert) {
    assert.timeout(2000);

    const joinResponse = deferred();
    const staleRoom = {
      ...this.room,
      active_participants: [{ id: this.currentUser.id, role: "listener" }],
    };

    pretender.post("/live/rooms/1/join", () =>
      joinResponse.promise.then(() =>
        response({
          room: JSON.parse(JSON.stringify(staleRoom)),
        })
      )
    );

    const join = this.subject.join(this.room);
    await wait(10);

    this.rooms.emit(1, {
      type: "participants",
      participants: [
        { id: this.currentUser.id, role: "listener" },
        { id: 2, role: "speaker" },
        { id: 30, role: "speaker" },
      ],
    });

    joinResponse.resolve();
    await join;
    await wait(10);

    assert.strictEqual(
      FakeRTCPeerConnection.created,
      2,
      "creates peers for participants that joined while the room was still connecting"
    );
  });

  test("join still uses the join response when no newer participant broadcast arrived", async function (assert) {
    const responseRoom = {
      ...this.room,
      active_participants: [
        { id: this.currentUser.id, role: "listener" },
        { id: 2, role: "speaker" },
        { id: 30, role: "speaker" },
      ],
    };

    pretender.post("/live/rooms/1/join", () =>
      response({
        room: JSON.parse(JSON.stringify(responseRoom)),
      })
    );

    await this.subject.join(this.room);
    await wait(10);

    assert.strictEqual(
      FakeRTCPeerConnection.created,
      2,
      "creates peers for participants only present in the fresher join response"
    );
  });

  test("kicked while connecting cancels the pending join", async function (assert) {
    assert.timeout(2000);

    const joinResponse = deferred();

    pretender.post("/live/rooms/1/join", () =>
      joinResponse.promise.then(() =>
        response({
          room: JSON.parse(JSON.stringify(this.room)),
        })
      )
    );

    const join = this.subject.join(this.room);
    await wait(10);

    this.rooms.emit(1, { type: "kicked" });
    await wait(10);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "drops back to idle immediately after the kick"
    );

    joinResponse.resolve();
    await join;
    await wait(10);

    assert.strictEqual(
      this.subject.connectionStateFor(1),
      "idle",
      "stays idle after the late join response arrives"
    );
    assert.strictEqual(
      FakeRTCPeerConnection.created,
      0,
      "does not create peers after a connect-time kick"
    );
  });

  test("join replays queued connect-time signals for existing peers", async function (assert) {
    assert.timeout(2000);

    const joinResponse = deferred();
    let signalRequests = 0;

    pretender.post("/live/rooms/1/join", () =>
      joinResponse.promise.then(() =>
        response({
          room: JSON.parse(JSON.stringify(this.room)),
        })
      )
    );
    pretender.post("/live/rooms/1/signal", () => {
      signalRequests++;
      return response({});
    });

    const join = this.subject.join(this.room);
    await wait(10);

    this.rooms.emit(1, {
      type: "signal",
      sender_id: 2,
      data: { type: "offer", sdp: "queued-offer" },
    });

    joinResponse.resolve();
    await join;
    // Wait past the signaling HTTP batch window (200ms); the offer fallback
    // retry is parked far out by SAFE_PEER_TIMING, so a single request proves
    // the answer was sent via the immediate replay rather than the fallback.
    await wait(300);

    assert.strictEqual(
      signalRequests,
      1,
      "sends an answer immediately after join instead of waiting for the fallback retry"
    );
  });

  test("join offers deterministically based on user id to avoid glare", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];

    // Current user id is higher than the existing peer's, so it must NOT
    // offer immediately (that is what caused glare); the lower-id peer owns
    // the immediate offer. A short fallback offer fires only if the peer
    // never offers — shrink its delay so the test can await it.
    setPeerTimingForTesting({ ...SAFE_PEER_TIMING, offerRetryBaseDelayMs: 50 });
    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      return response({});
    });

    try {
      await this.subject.join(this.room);
      await wait(50);

      assert.strictEqual(
        signalRequests.length,
        0,
        "does not send an immediate offer when the current user id is higher than the peer id"
      );

      await waitUntil(() => signalRequests.length === 1, 1500);

      assert.deepEqual(
        signalRequests[0],
        { recipientId: 2, type: "offer", sdp: "fake-offer" },
        "sends a fallback offer to the lower-id peer after the short retry delay"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("higher-id peer joining a populated room connects to the lower-id peer without glare", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];

    // The reported regression: a new participant whose id is higher than an
    // already-connected peer's joins the room. With the deterministic
    // offerer the joiner does not offer; it answers the lower-id peer and
    // ends up connected with that peer's audio, without waiting for the 30s
    // connection timeout.
    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      return response({});
    });

    try {
      await this.subject.join(this.room);
      await wait(50);

      assert.strictEqual(
        signalRequests.length,
        0,
        "does not send a competing offer that would collide with the peer's"
      );

      const pc = FakeRTCPeerConnection.instances[0];

      // The lower-id peer owns the immediate offer.
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "peer-offer" },
      });
      await waitUntil(() => signalRequests.length === 1, 1500);

      assert.deepEqual(
        signalRequests[0],
        { recipientId: 2, type: "answer", sdp: "fake-answer" },
        "answers the lower-id peer's offer instead of racing it with its own"
      );
      assert.strictEqual(
        pc.signalingState,
        "stable",
        "negotiation completes without leaving a dangling local offer"
      );

      // The peer's audio track arrives and is exposed to the room.
      const remoteTrack = createFakeTrack("peer-2-track");
      const remoteStream = createFakeStream("peer-2-stream", remoteTrack);
      pc.ontrack({ streams: [remoteStream], track: remoteTrack });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "peer-2-track")
          ),
        "exposes the peer's audio stream after negotiation completes"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("processes a batched signal envelope's events in order", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];

    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      return response({});
    });

    try {
      await this.subject.join(this.room);
      await wait(50);

      // One envelope per recipient: the offer plus its trickle candidate ride
      // in a single ordered event batch.
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        events: [
          { type: "offer", sdp: "peer-offer" },
          {
            type: "candidate",
            candidate: {
              candidate: "candidate:1 1 UDP 2122252543 127.0.0.1 3478 typ host",
              sdpMid: "0",
            },
          },
        ],
      });
      await waitUntil(() => signalRequests.length === 1, 1500);

      assert.deepEqual(
        signalRequests[0],
        { recipientId: 2, type: "answer", sdp: "fake-answer" },
        "answers the offer delivered in a batched envelope"
      );

      const pc = FakeRTCPeerConnection.instances[0];
      await waitUntil(() => pc.addedCandidates.length === 1, 1500);
      assert.strictEqual(
        pc.addedCandidates[0].candidate,
        "candidate:1 1 UDP 2122252543 127.0.0.1 3478 typ host",
        "applies the candidate after the offer it followed in the batch"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  // Answers the remote offer over the first (and only) peer connection and
  // returns that connection once negotiation settled.
  async function answerRemoteOffer(context, senderId) {
    context.rooms.emit(1, {
      type: "signal",
      sender_id: senderId,
      data: { type: "offer", sdp: `peer-${senderId}-offer` },
    });
    await waitUntil(() => FakeRTCPeerConnection.instances.length >= 1, 1500);
    const pc = FakeRTCPeerConnection.instances[0];
    await waitUntil(
      () => pc.remoteDescription && pc.signalingState === "stable",
      1500
    );
    return pc;
  }

  test("drops a microphone track published by a stage listener", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    // A speaker keeps a connection to every listener so they can receive the
    // stage — the exact connection a modified listener client can abuse to
    // attach a microphone track the server would never let it unmute.
    this.room.membership = { role_name: "speaker" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "listener" },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);

      let stopped = false;
      const remoteTrack = createFakeTrack("listener-mic");
      remoteTrack.stop = () => (stopped = true);
      pc.ontrack({
        streams: [createFakeStream("listener-stream", remoteTrack)],
        track: remoteTrack,
      });
      await wait(10);

      assert.strictEqual(
        this.subject.remoteStreamsFor(1).length,
        0,
        "audio from a role that cannot publish is never registered or played"
      );
      assert.true(stopped, "the disallowed track is stopped");
    } finally {
      audioEnvironment.restore();
    }
  });

  test("plays a stage speaker's microphone and keeps a listener's transceivers receive-only", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    // The default room: current user is a listener, user 2 is a speaker.
    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);

      assert.true(
        pc.transceivers.every(
          (transceiver) => transceiver.direction === "recvonly"
        ),
        "a listener's pre-negotiated transceivers never advertise sending"
      );

      const remoteTrack = createFakeTrack("speaker-mic");
      pc.ontrack({
        streams: [createFakeStream("speaker-stream", remoteTrack)],
        track: remoteTrack,
      });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "speaker-mic")
          ),
        "audio from a role allowed to publish plays normally"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("drops a video track when the room does not allow video", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.video_enabled = false;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      {
        id: 2,
        role: "participant",
        is_video_on: true,
        can_publish_video: true,
      },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);

      pc.ontrack({ streams: [], track: createFakeTrack("rogue-cam", "video") });
      await wait(10);

      assert.strictEqual(
        this.subject.remoteStreamsFor(1).length,
        0,
        "video is dropped while the room's media policy disallows it"
      );

      this.room.video_enabled = true;
      pc.ontrack({ streams: [], track: createFakeTrack("real-cam", "video") });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "real-cam")
          ),
        "video registers once the room allows it"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  module("mesh media entitlements on the roster", function (nestedHooks) {
    nestedHooks.beforeEach(function () {
      this.room.room_type = "open";
      this.room.membership.role_name = "participant";
      this.room.video_enabled = true;

      this.emitPeer = (peer) => {
        const participants = [
          { id: this.currentUser.id, role: "participant" },
          { id: 2, role: "participant", ...peer },
        ];
        this.room.active_participants = participants;
        this.rooms.emit(1, { type: "participants", participants });
      };

      this.peerTrackIds = () => ({
        // Registration order depends on when the roster lands relative to
        // ontrack, which isn't what these tests are about.
        media: (this.subject.remoteStreamFor(1, 2)?.getTracks() || [])
          .map((track) => track.id)
          .sort(),
        screenVideo: (
          this.subject.remoteScreenStreamFor(1, 2)?.getTracks() || []
        )
          .map((track) => track.id)
          .sort(),
        screenAudio: this.subject.remoteScreenAudioStreams
          .flatMap((stream) => stream.getTracks())
          .map((track) => track.id),
      });

      this.audioEnvironment = installFakeAudioEnvironment({
        rawStream: createFakeStream("raw-stream", createFakeTrack("raw-track")),
        processedStream: createFakeStream(
          "processed-stream",
          createFakeTrack("processed-track")
        ),
      });
    });

    nestedHooks.afterEach(function () {
      this.audioEnvironment.restore();
    });

    // Roster handling is async; compare as strings so a failure reports the
    // actual track ids rather than "[object Object]".
    async function assertPeerTracks(context, assert, expected, label) {
      const matches = () =>
        JSON.stringify(context.peerTrackIds()) === JSON.stringify(expected);
      await waitUntil(matches, 500).catch(() => {});

      assert.strictEqual(
        JSON.stringify(context.peerTrackIds()),
        JSON.stringify(expected),
        label
      );
    }

    async function joinWithSharingPeer(context) {
      context.room.active_participants = [
        { id: context.currentUser.id, role: "participant" },
        {
          id: 2,
          role: "participant",
          is_screen_sharing: true,
          can_publish_video: true,
          can_screen_share: true,
        },
      ];

      await context.subject.join(context.room);
      await wait(50);

      const pc = await answerRemoteOffer(context, 2);
      const micTrack = createFakeTrack("peer-2-mic");
      pc.ontrack({
        streams: [createFakeStream("peer-2-stream", micTrack)],
        track: micTrack,
      });

      context.emitPeer({
        is_screen_sharing: true,
        can_publish_video: true,
        can_screen_share: true,
      });
    }

    test("a lost entitlement drops video and screen audio but keeps the mic", async function (assert) {
      assert.timeout(2000);
      await joinWithSharingPeer(this);

      await assertPeerTracks(
        this,
        assert,
        {
          media: ["peer-2-mic"],
          screenVideo: ["video-receiver-3"],
          screenAudio: ["audio-receiver-2"],
        },
        "an entitled sharer's screen and its audio play"
      );

      this.emitPeer({ is_screen_sharing: true });

      await assertPeerTracks(
        this,
        assert,
        { media: ["peer-2-mic"], screenVideo: [], screenAudio: [] },
        "only the microphone survives losing both entitlements"
      );
    });

    test("losing only screen sharing while sharing both drops screen media and keeps camera and mic", async function (assert) {
      assert.timeout(2000);
      await joinWithSharingPeer(this);

      this.emitPeer({
        is_video_on: true,
        is_screen_sharing: true,
        can_publish_video: true,
        can_screen_share: true,
      });

      await assertPeerTracks(
        this,
        assert,
        {
          media: ["peer-2-mic", "video-receiver-1"],
          screenVideo: ["video-receiver-3"],
          screenAudio: ["audio-receiver-2"],
        },
        "both camera and screen play when entitled to both"
      );

      this.emitPeer({
        is_video_on: true,
        is_screen_sharing: true,
        can_publish_video: true,
      });

      await assertPeerTracks(
        this,
        assert,
        {
          media: ["peer-2-mic", "video-receiver-1"],
          screenVideo: [],
          screenAudio: [],
        },
        "screen video and screen audio are dropped while camera and mic survive"
      );
    });

    test("a sender who only stops publishing keeps its idle tracks", async function (assert) {
      assert.timeout(2000);
      await joinWithSharingPeer(this);

      this.emitPeer({ can_publish_video: true, can_screen_share: true });

      await assertPeerTracks(
        this,
        assert,
        {
          media: ["peer-2-mic"],
          screenVideo: ["video-receiver-3"],
          screenAudio: ["audio-receiver-2"],
        },
        "nothing is revoked, so the tracks stay registered for the next share"
      );
    });

    test("screen audio comes back when a revoked entitlement is restored", async function (assert) {
      assert.timeout(2000);
      await joinWithSharingPeer(this);

      this.emitPeer({ is_screen_sharing: true, can_publish_video: true });
      await assertPeerTracks(
        this,
        assert,
        { media: ["peer-2-mic"], screenVideo: [], screenAudio: [] },
        "revoked"
      );

      this.emitPeer({
        is_screen_sharing: true,
        can_publish_video: true,
        can_screen_share: true,
      });

      await assertPeerTracks(
        this,
        assert,
        {
          media: ["peer-2-mic"],
          screenVideo: ["video-receiver-3"],
          screenAudio: ["audio-receiver-2"],
        },
        "the pre-negotiated screen and its audio are registered again"
      );
    });
  });

  test("re-enabling a room's media restores publishing without a fresh payload", function (assert) {
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.video_enabled = false;

    assert.false(this.subject.videoAllowedIn(this.room), "off with the room");
    assert.false(this.subject.screenShareAllowedIn(this.room));

    this.room.video_enabled = true;

    assert.true(
      this.subject.videoAllowedIn(this.room),
      "the per-user right was kept, so the room flag alone turns it back on"
    );
    assert.true(this.subject.screenShareAllowedIn(this.room));
  });

  test("keeps a pre-negotiated video track alive until its sender may publish", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);

      let stopped = false;
      const idleTrack = createFakeTrack("idle-cam", "video");
      idleTrack.stop = () => (stopped = true);
      pc.ontrack({ streams: [], track: idleTrack });
      await wait(10);

      assert.strictEqual(
        this.subject.remoteStreamsFor(1).length,
        0,
        "an unentitled sender's video is not registered"
      );
      assert.false(
        stopped,
        "the receiver track survives, since the transceiver never delivers another"
      );

      this.room.active_participants = [
        { id: this.currentUser.id, role: "participant" },
        { id: 2, role: "participant", can_publish_video: true },
      ];
      pc.ontrack({
        streams: [],
        track: createFakeTrack("entitled-idle-cam", "video"),
      });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "entitled-idle-cam")
          ),
        "an entitled sender's video registers before it starts publishing"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a roster refresh drops media from a participant demoted to listener", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    this.room.membership = { role_name: "speaker" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "speaker" },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);

      const remoteTrack = createFakeTrack("peer-2-mic");
      pc.ontrack({
        streams: [createFakeStream("peer-2-stream", remoteTrack)],
        track: remoteTrack,
      });
      await wait(10);

      assert.strictEqual(
        this.subject.remoteStreamsFor(1).length,
        1,
        "the other speaker's audio plays while both hold speaking roles"
      );

      // Demotion arriving as a roster refresh, not a role_change message: the
      // connection survives (a speaker still transmits to the listener) but
      // the demoted participant's registered media must stop immediately.
      this.rooms.emit(1, {
        type: "participants",
        participants: [
          { id: this.currentUser.id, role: "speaker" },
          { id: 2, role: "listener" },
        ],
      });
      await wait(20);

      assert.strictEqual(
        this.subject.remoteStreamsFor(1).length,
        0,
        "the demoted participant's registered media is dropped"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("slow mic, lower-id local user: queued offer is answered on grant without a competing offer", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];
    const micGranted = deferred();
    navigator.mediaDevices.getUserMedia = () =>
      micGranted.promise.then(() => rawStream);

    // Local user is the designated (lower-id) offerer, but is slow to grant
    // mic access. The higher-id peer's fallback offer arrives while the
    // permission prompt is still open, so it is answered instead of raced.
    // Keep the fallback delay small so a broken cancelation would fire well
    // inside the observation window below.
    setPeerTimingForTesting({
      ...SAFE_PEER_TIMING,
      offerRetryBaseDelayMs: 200,
    });
    this.currentUser.id = 2;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 50, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(...signalsFrom(request));
      return response({});
    });

    try {
      const join = this.subject.join(this.room);
      await wait(20);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: { type: "offer", sdp: "peer-offer" },
      });
      await wait(20);

      assert.strictEqual(
        FakeRTCPeerConnection.created,
        0,
        "does not create peers or signal before microphone permission is granted"
      );
      assert.strictEqual(
        signalRequests.length,
        0,
        "queues the inbound offer instead of acting on it while connecting"
      );

      micGranted.resolve();
      await join;
      await waitUntil(() => signalRequests.length === 1, 1000);
      // Wait 3x past the 200ms fallback delay to prove no late competing
      // offer fires.
      await wait(600);

      const pc = FakeRTCPeerConnection.instances[0];
      assert.deepEqual(
        signalRequests,
        [{ recipientId: 50, type: "answer", sdp: "fake-answer" }],
        "answers the queued offer and never sends a competing offer"
      );
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        1,
        "connects on a single peer connection"
      );
      assert.strictEqual(
        pc.signalingState,
        "stable",
        "ends negotiation in a stable state"
      );

      const remoteTrack = createFakeTrack("peer-50-track");
      const remoteStream = createFakeStream("peer-50-stream", remoteTrack);
      pc.ontrack({ streams: [remoteStream], track: remoteTrack });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "peer-50-track")
          ),
        "exposes the peer's audio after a slow-permission join"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("slow mic, higher-id local user: queued offer is answered on grant without a competing offer", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];
    const micGranted = deferred();
    navigator.mediaDevices.getUserMedia = () =>
      micGranted.promise.then(() => rawStream);

    // Local user is higher-id, so the lower-id peer owns the offer. That
    // offer lands while the mic prompt is open; on grant the local user
    // must answer it rather than racing it with a fallback offer. Keep the
    // fallback delay small so a broken cancelation would fire well inside
    // the observation window below.
    setPeerTimingForTesting({
      ...SAFE_PEER_TIMING,
      offerRetryBaseDelayMs: 200,
    });
    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      return response({});
    });

    try {
      const join = this.subject.join(this.room);
      await wait(20);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "peer-offer" },
      });
      await wait(20);

      micGranted.resolve();
      await join;
      await waitUntil(() => signalRequests.length === 1, 1000);
      // Wait 3x past the 200ms fallback delay to prove no late competing
      // offer fires.
      await wait(600);

      const pc = FakeRTCPeerConnection.instances[0];
      assert.deepEqual(
        signalRequests,
        [{ recipientId: 2, type: "answer", sdp: "fake-answer" }],
        "answers the queued offer and never sends a competing fallback offer"
      );
      assert.strictEqual(
        pc.signalingState,
        "stable",
        "ends negotiation in a stable state"
      );

      const remoteTrack = createFakeTrack("peer-2-track");
      const remoteStream = createFakeStream("peer-2-stream", remoteTrack);
      pc.ontrack({ streams: [remoteStream], track: remoteTrack });
      await wait(10);

      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "peer-2-track")
          ),
        "exposes the peer's audio after a slow-permission join"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("join with both a lower- and higher-id peer only offers to the higher-id one", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];

    // Local id sits between the two peers: it owns the offer to the
    // higher-id peer (99) and waits for the lower-id peer (2) to offer.
    this.currentUser.id = 10;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
      { id: 99, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      return response({});
    });

    try {
      await this.subject.join(this.room);
      await waitUntil(() => signalRequests.length === 1, 1000);

      assert.deepEqual(
        signalRequests,
        [{ recipientId: 99, type: "offer", sdp: "fake-offer" }],
        "offers immediately only to the higher-id peer, not the lower-id one"
      );

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "peer-offer" },
      });
      await waitUntil(() => signalRequests.length === 2, 1000);

      assert.deepEqual(
        signalRequests[1],
        { recipientId: 2, type: "answer", sdp: "fake-answer" },
        "answers the lower-id peer when its offer arrives"
      );
      assert.false(
        signalRequests.some(
          (request) => request.recipientId === 2 && request.type === "offer"
        ),
        "never sends a competing offer to the lower-id peer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("honors an early offer from a participant whose presence has not propagated yet", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const signalRequests = [];
    const signalSessionIds = [];

    // The regression: two peers join near-simultaneously. The other peer
    // gathers and offers before our presence broadcast lists it, so
    // active_participants still only contains us when its offer arrives.
    // Gating on the local roster used to silently drop that offer and strand
    // the connection; the relay is server-attested (the server only relays
    // for senders holding a live participant session), so we must answer it.
    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(signalPayloadFrom(request));
      signalSessionIds.push(
        new URLSearchParams(request.requestBody).get("participant_session_id")
      );
      return response({});
    });

    try {
      await this.subject.join(this.room);
      await wait(50);

      assert.strictEqual(
        signalRequests.length,
        0,
        "is alone in the room per presence, so sends nothing on its own"
      );

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        sender: { id: 2, username: "early-bird" },
        data: { type: "offer", sdp: "early-offer" },
      });
      await waitUntil(() => signalRequests.length === 1, 1500);

      assert.deepEqual(
        signalRequests[0],
        { recipientId: 2, type: "answer", sdp: "fake-answer" },
        "answers the early offer despite the sender being absent from presence"
      );
      assert.strictEqual(
        signalSessionIds[0],
        "session-abc",
        "authenticates the answer with the join's participant session"
      );
      assert.true(
        (this.room.active_participants || []).some(
          (participant) => Number(participant.id) === 2
        ),
        "renders the server-serialized sender as a provisional participant"
      );

      const pc = FakeRTCPeerConnection.instances[0];
      assert.strictEqual(
        pc.remoteDescription.sdp,
        "early-offer",
        "applies the early offer as the remote description"
      );
      assert.strictEqual(
        pc.signalingState,
        "stable",
        "completes negotiation rather than dropping the offer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("queues an early ICE candidate that arrives before its offer and applies it once engaged", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", () => response({}));

    const candidate = {
      candidate: "candidate:1 1 UDP 2122252543 127.0.0.1 3478 typ host",
      sdpMid: "0",
      sdpMLineIndex: 0,
    };

    try {
      await this.subject.join(this.room);
      await wait(50);

      // A candidate can land a beat ahead of its offer; with no peer yet it
      // must be stashed, not dropped.
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "candidate", candidate },
      });
      await wait(20);

      assert.strictEqual(
        FakeRTCPeerConnection.created,
        0,
        "does not create a peer from a lone candidate"
      );

      // The offer then engages the peer, which flushes the queued candidate.
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "early-offer" },
      });
      await waitUntil(() => FakeRTCPeerConnection.instances.length === 1, 1500);

      const pc = FakeRTCPeerConnection.instances[0];
      await waitUntil(() => pc.addedCandidates.length === 1, 1000);

      assert.strictEqual(
        pc.addedCandidates[0].candidate,
        candidate.candidate,
        "applies the candidate that arrived before the offer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("keeps an early-offer peer alive through stale participant snapshots", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", () => response({}));

    const candidate = {
      candidate: "candidate:1 1 UDP 2122252543 127.0.0.1 3478 typ host",
      sdpMid: "0",
      sdpMLineIndex: 0,
    };

    try {
      await this.subject.join(this.room);
      await wait(50);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "early-offer" },
      });
      await waitUntil(() => FakeRTCPeerConnection.instances.length === 1);

      this.rooms.emit(1, {
        type: "participants",
        participants: [{ id: this.currentUser.id, role: "participant" }],
      });
      await wait(20);

      const pc = FakeRTCPeerConnection.instances[0];
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        1,
        "keeps the peer created by the early targeted offer"
      );

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "candidate", candidate },
      });
      await waitUntil(() => pc.addedCandidates.length === 1);

      assert.strictEqual(
        pc.addedCandidates[0].candidate,
        candidate.candidate,
        "applies candidates while waiting for presence to include the peer"
      );

      this.rooms.emit(1, {
        type: "participants",
        participants: [
          { id: this.currentUser.id, role: "participant" },
          { id: 2, role: "participant" },
        ],
      });
      await wait(20);

      assert.strictEqual(
        FakeRTCPeerConnection.created,
        1,
        "does not recreate the peer once presence catches up"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("recreates the peer when the remote restarts ICE after a rejoin", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    // Local user is higher-id, so it answers the peer rather than offering.
    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", () => response({}));

    const offer = (ufrag) => ({
      type: "offer",
      sdp: `v=0\r\na=ice-ufrag:${ufrag}\r\na=ice-pwd:secret\r\n`,
    });

    try {
      await this.subject.join(this.room);
      await wait(20);

      this.rooms.emit(1, { type: "signal", sender_id: 2, data: offer("AAAA") });
      await wait(20);
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        1,
        "creates a single peer for the initial offer"
      );

      // A resent offer with the same ICE ufrag is not a restart; keep the peer.
      this.rooms.emit(1, { type: "signal", sender_id: 2, data: offer("AAAA") });
      await wait(20);
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        1,
        "does not recreate the peer when the ICE ufrag is unchanged"
      );

      // A fresh offer with a NEW ufrag means the peer left and rejoined; the
      // stale transport can't recover, so the peer must be rebuilt.
      this.rooms.emit(1, { type: "signal", sender_id: 2, data: offer("BBBB") });
      await waitUntil(() => FakeRTCPeerConnection.created === 2, 1000);

      const freshPc = FakeRTCPeerConnection.instances.at(-1);
      assert.true(
        freshPc.remoteDescription.sdp.includes("ice-ufrag:BBBB"),
        "applies the restarted offer on the freshly created peer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("inbound recovery signals cancel a pending peer restart", async function (assert) {
    assert.timeout(5000);

    // Short restart delay so a restart that survives the cancelation would
    // fire well inside the observation window below.
    setPeerTimingForTesting({
      ...SAFE_PEER_TIMING,
      restartDisconnectedDelayMs: 400,
    });

    let signalRequests = 0;

    pretender.post("/live/rooms/1/signal", () => {
      signalRequests++;
      return response({});
    });

    await this.subject.join(this.room);
    await wait(50);

    const pc = FakeRTCPeerConnection.instances[0];
    pc.connectionState = "disconnected";
    pc.onconnectionstatechange();

    // The recovery offer is emitted immediately, so its handling (which
    // cancels the pending restart) only races the restart timer across a
    // microtask hop, not across fixed waits.
    this.rooms.emit(1, {
      type: "signal",
      sender_id: 2,
      data: { type: "offer", sdp: "recovery-offer" },
    });
    await waitUntil(() => signalRequests === 1, 1000);
    // Wait 3x past the restart delay to prove the canceled timer stays dead.
    await wait(1200);

    assert.strictEqual(
      signalRequests,
      1,
      "sends only the recovery answer and does not fire a stale restart offer"
    );
    assert.strictEqual(
      FakeRTCPeerConnection.created,
      1,
      "keeps the existing peer instead of recreating it after recovery signaling"
    );
  });

  test("enabling noise suppression preserves mute state across multiple peers", async function (assert) {
    const rawTrack = createFakeTrack("raw-track");
    const processedTrack = createFakeTrack("processed-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const processedStream = createFakeStream(
      "processed-stream",
      processedTrack
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream,
    });

    this.room.membership.role_name = "speaker";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "speaker" },
      { id: 30, role: "speaker" },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      this.subject.toggleMute();

      await this.subject.setNoiseSuppressionMode("ai:dtln");

      assert.true(
        this.subject.noiseSuppressionEnabled,
        "marks noise suppression as enabled"
      );
      assert.strictEqual(
        this.subject.localStream,
        processedStream,
        "swaps to the processed stream"
      );

      FakeRTCPeerConnection.instances.forEach((pc, index) => {
        const sender = pc.getSenders()[0];

        assert.strictEqual(
          sender.track,
          processedTrack,
          `peer ${index + 1} switches to the processed track`
        );
        assert.false(
          sender.track.enabled,
          `peer ${index + 1} keeps the muted state after the stream swap`
        );
      });
    } finally {
      audioEnvironment.restore();
    }
  });

  test("disabling noise suppression preserves mute state across multiple peers", async function (assert) {
    const rawTrack = createFakeTrack("raw-track");
    const processedTrack = createFakeTrack("processed-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const processedStream = createFakeStream(
      "processed-stream",
      processedTrack
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream,
    });

    this.room.membership.role_name = "speaker";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "speaker" },
      { id: 30, role: "speaker" },
    ];

    localStorage.setItem("voice:noise-suppression-mode", "ai:dtln");

    try {
      await this.subject.join(this.room);
      await wait(50);

      this.subject.toggleMute();
      await this.subject.setNoiseSuppressionMode("standard");

      assert.false(
        this.subject.noiseSuppressionEnabled,
        "marks noise suppression as disabled"
      );
      assert.strictEqual(
        this.subject.localStream,
        rawStream,
        "restores the raw microphone stream"
      );
      assert.strictEqual(
        audioEnvironment.sourceStreams.filter((stream) => stream === rawStream)
          .length,
        2,
        "rebinds the local speaking monitor to the restored raw stream"
      );

      FakeRTCPeerConnection.instances.forEach((pc, index) => {
        const sender = pc.getSenders()[0];

        assert.strictEqual(
          sender.track,
          rawTrack,
          `peer ${index + 1} switches back to the raw track`
        );
        assert.false(
          sender.track.enabled,
          `peer ${index + 1} keeps the muted state after restoring the raw stream`
        );
      });
    } finally {
      localStorage.removeItem("voice:noise-suppression");
      localStorage.removeItem("voice:noise-suppression-mode");
      audioEnvironment.restore();
    }
  });

  test("changing the noise suppression mode without a microphone only stores the preference", async function (assert) {
    try {
      await this.subject.setNoiseSuppressionMode("ai:dtln");

      assert.strictEqual(
        this.subject.noiseSuppressionMode,
        "ai:dtln",
        "marks AI suppression as preferred for the next mic acquisition"
      );
      assert.strictEqual(
        localStorage.getItem("voice:noise-suppression-mode"),
        "ai:dtln",
        "persists the preference"
      );

      await this.subject.setNoiseSuppressionMode("standard");

      assert.strictEqual(
        this.subject.noiseSuppressionMode,
        "standard",
        "marks standard suppression as preferred"
      );
      assert.strictEqual(
        localStorage.getItem("voice:noise-suppression-mode"),
        "standard",
        "persists the new mode"
      );
    } finally {
      localStorage.removeItem("voice:noise-suppression-mode");
    }
  });

  test("leaving the room page stops an active camera publication", async function (assert) {
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.siteSettings.live_video_max_publishers = 8;

    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant", watching_video: true },
    ];

    const stateRequests = [];
    pretender.post("/live/rooms/1/state", (request) => {
      stateRequests.push(
        Object.fromEntries(new URLSearchParams(request.requestBody))
      );
      return response({});
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });

    let cameraStopped = false;
    const cameraTrack = {
      id: "camera-track",
      kind: "video",
      enabled: true,
      contentHint: "",
      stop() {
        cameraStopped = true;
      },
      addEventListener() {},
    };
    const cameraStream = {
      id: "camera-stream",
      getTracks: () => [cameraTrack],
      getVideoTracks: () => [cameraTrack],
    };

    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video ? cameraStream : rawStream;

    try {
      await this.subject.join(this.room);
      await wait(50);

      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();

      assert.strictEqual(
        this.subject.localVideoKind,
        "camera",
        "camera publication starts from the room page"
      );

      const requestsBeforeLeave = stateRequests.length;
      this.subject.setWatching(1, false);
      await wait(10);

      assert.strictEqual(
        this.subject.localVideoKind,
        null,
        "publication stops when the user leaves the room page"
      );
      assert.true(
        cameraStopped,
        "the camera track is stopped so the device light turns off"
      );

      const leaveRequests = stateRequests.slice(requestsBeforeLeave);
      assert.deepEqual(
        leaveRequests,
        [
          {
            watching: "false",
            video: "false",
            screen: "false",
            participant_session_id: "session-abc",
          },
        ],
        "page leave sends one combined state request so concurrent " +
          "read-modify-write updates cannot resurrect stale publisher flags"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  function createFakeCameraTrack(id) {
    return {
      id,
      kind: "video",
      enabled: true,
      contentHint: "",
      stopped: false,
      stop() {
        this.stopped = true;
      },
      addEventListener() {},
    };
  }

  function createEndableCameraTrack(id) {
    const track = createFakeCameraTrack(id);
    let ended;
    track.addEventListener = (event, callback) => {
      if (event === "ended") {
        ended = callback;
      }
    };
    track.end = () => ended?.();
    return track;
  }

  function createFakeCameraStream(id, track) {
    return {
      id,
      getTracks: () => [track],
      getVideoTracks: () => [track],
    };
  }

  function setupCameraRoom(context) {
    context.room.video_allowed = true;
    context.room.screen_share_allowed = true;
    context.siteSettings.live_video_max_publishers = 8;

    context.room.room_type = "open";
    context.room.video_enabled = true;
    context.room.membership = { role_name: "participant" };
    context.room.active_participants = [
      { id: context.currentUser.id, role: "participant" },
    ];

    pretender.post("/live/rooms/1/state", () => response({}));
  }

  test("explicit camera toggles update the remembered preference", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraTrack = createFakeCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video ? cameraStream : rawStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);

      await this.subject.toggleCamera();

      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        "true",
        "remembers a successfully started camera"
      );

      await this.subject.toggleCamera();

      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        undefined,
        "clears the preference when the user turns the camera off"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a remembered camera restarts after leaving and joining another watched room", async function (assert) {
    setupCameraRoom(this);

    const secondRoom = {
      ...this.room,
      id: 2,
      name: "Second room",
      active_participants: [{ id: this.currentUser.id, role: "participant" }],
    };
    this.rooms.seedRoom(secondRoom);
    pretender.post("/live/rooms/2/join", () =>
      response({
        participant_session_id: "session-def",
        room: JSON.parse(JSON.stringify(secondRoom)),
      })
    );
    pretender.post("/live/rooms/2/state", () => response({}));
    pretender.delete("/live/rooms/2/leave", () => response({}));

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraTracks = [];
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      const track = createFakeCameraTrack(
        `camera-track-${cameraTracks.length}`
      );
      cameraTracks.push(track);
      return createFakeCameraStream(
        `camera-stream-${cameraTracks.length}`,
        track
      );
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();

      this.subject.leave(this.room, { keepLocalStream: true });

      assert.true(
        cameraTracks[0].stopped,
        "releases the first room's camera track while preserving intent"
      );

      await this.subject.join(secondRoom);
      this.subject.setWatching(2, true);
      await waitUntil(() => this.subject.localVideoKind === "camera");

      assert.strictEqual(
        cameraTracks.length,
        2,
        "acquires a fresh camera stream without another camera-button click"
      );
      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        "true",
        "keeps the remembered camera preference"
      );
    } finally {
      this.subject.leave(secondRoom, { keepLocalStream: true });
      audioEnvironment.restore();
    }
  });

  test("a remembered camera waits for a visible call surface", async function (assert) {
    setupCameraRoom(this);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      cameraCaptures++;
      const track = createFakeCameraTrack("camera-track");
      return createFakeCameraStream("camera-stream", track);
    };

    try {
      await this.subject.join(this.room);
      await wait(20);

      assert.strictEqual(
        cameraCaptures,
        0,
        "does not capture while the room has no visible controls"
      );

      this.subject.setWatching(1, true);
      await waitUntil(() => this.subject.localVideoKind === "camera");

      assert.strictEqual(
        cameraCaptures,
        1,
        "captures after the room page or call widget becomes visible"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a pending camera restore is deduplicated and canceled when its controls disappear", async function (assert) {
    setupCameraRoom(this);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraGranted = deferred();
    const cameraTrack = createFakeCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      cameraCaptures++;
      return cameraGranted.promise;
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      this.subject.setWatching(1, true);
      await waitUntil(() => cameraCaptures === 1);

      this.subject.setWatching(1, false);
      cameraGranted.resolve(cameraStream);
      await waitUntil(() => cameraTrack.stopped);

      assert.strictEqual(
        cameraCaptures,
        1,
        "uses one capture request for repeated watching updates"
      );
      assert.strictEqual(
        this.subject.localVideoKind,
        null,
        "does not publish after the visible controls disappear"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("an in-flight camera restore does not replace an explicit screen share when keepCameraWhileScreenSharing is off", async function (assert) {
    setupCameraRoom(this);
    this.subject.setKeepCameraWhileScreenSharing(false);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraGranted = deferred();
    const cameraTrack = createFakeCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    const screenTrack = createFakeCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video ? cameraGranted.promise : rawStream;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleScreenShare();

      cameraGranted.resolve(cameraStream);
      await waitUntil(() => cameraTrack.stopped);

      assert.strictEqual(
        this.subject.localVideoKind,
        "screen",
        "keeps the explicitly selected screen share active"
      );
      assert.false(
        screenTrack.stopped,
        "does not stop the screen track when camera capture resolves"
      );
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("stopping a screen share restores the previously enabled camera when keepCameraWhileScreenSharing is off", async function (assert) {
    setupCameraRoom(this);
    this.subject.setKeepCameraWhileScreenSharing(false);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraTracks = [];
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      const track = createFakeCameraTrack(
        `camera-track-${cameraTracks.length}`
      );
      cameraTracks.push(track);
      return createFakeCameraStream(
        `camera-stream-${cameraTracks.length}`,
        track
      );
    };
    const screenTrack = createFakeCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();
      await this.subject.toggleScreenShare();

      assert.strictEqual(
        this.subject.localVideoKind,
        "screen",
        "replaces the camera with the screen share"
      );
      assert.false(
        this.subject.localCameraActive,
        "stops the camera when keepCameraWhileScreenSharing is off"
      );

      await this.subject.toggleScreenShare();
      await waitUntil(() => this.subject.localVideoKind === "camera");

      assert.strictEqual(
        cameraTracks.length,
        2,
        "reacquires the camera after screen sharing stops"
      );
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("stopping a screen share keeps a previously disabled camera off", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (constraints?.video) {
        cameraCaptures++;
      }
      return rawStream;
    };
    const screenTrack = createFakeCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleScreenShare();
      await this.subject.toggleScreenShare();
      await wait(20);

      assert.strictEqual(
        cameraCaptures,
        0,
        "does not acquire a camera without a remembered camera-on choice"
      );
      assert.strictEqual(this.subject.localVideoKind, null, "leaves video off");
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("the browser's stop-sharing action restores the previously enabled camera when keepCameraWhileScreenSharing is off", async function (assert) {
    setupCameraRoom(this);
    this.subject.setKeepCameraWhileScreenSharing(false);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      cameraCaptures++;
      const track = createFakeCameraTrack(`camera-track-${cameraCaptures}`);
      return createFakeCameraStream(`camera-stream-${cameraCaptures}`, track);
    };
    const screenTrack = createEndableCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();
      await this.subject.toggleScreenShare();

      screenTrack.end();
      await waitUntil(
        () => this.subject.localVideoKind === "camera" && cameraCaptures === 2
      );

      assert.strictEqual(
        this.subject.localVideoKind,
        "camera",
        "restores the camera after the browser ends screen capture"
      );
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("keeps camera and screen share active simultaneously by default and syncs both mesh transceivers", async function (assert) {
    setupCameraRoom(this);
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant", watching_video: true },
      { id: 2, role: "participant", watching_video: true },
    ];
    const statePayloads = [];
    pretender.post("/live/rooms/1/state", (request) => {
      statePayloads.push(new URLSearchParams(request.requestBody));
      return response(204, {});
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    const cameraTrack = createEndableCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }
      cameraCaptures++;
      return cameraStream;
    };
    const screenTrack = createEndableCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      await wait(50);
      this.subject.setWatching(1, true);

      const pc = FakeRTCPeerConnection.instances[0];
      await this.subject.toggleCamera();
      await this.subject.toggleScreenShare();

      assert.true(this.subject.localCameraActive, "camera stays active");
      assert.true(this.subject.localScreenActive, "screen share is active");
      assert.false(cameraTrack.stopped, "camera track is not stopped");
      assert.false(screenTrack.stopped, "screen track is live");

      const lastState = statePayloads.at(-1);
      assert.strictEqual(
        lastState.get("video"),
        "true",
        "broadcasts video=true"
      );
      assert.strictEqual(
        lastState.get("screen"),
        "true",
        "broadcasts screen=true simultaneously"
      );

      const videoTransceivers = pc
        .getTransceivers()
        .filter((t) => t.receiver.track.kind === "video");
      assert.strictEqual(
        videoTransceivers.length,
        2,
        "pre-negotiates two video transceivers"
      );
      assert.strictEqual(
        videoTransceivers[0].sender.track,
        cameraTrack,
        "sends camera on first video transceiver"
      );
      assert.strictEqual(
        videoTransceivers[1].sender.track,
        screenTrack,
        "sends screen share on second video transceiver"
      );

      // Browser stop-sharing keeps camera running without reacquiring it.
      screenTrack.end();
      await waitUntil(() => !this.subject.localScreenActive);

      assert.true(this.subject.localCameraActive, "camera stays on");
      assert.strictEqual(
        cameraCaptures,
        1,
        "does not reacquire the already-live camera"
      );
      assert.strictEqual(videoTransceivers[0].sender.track, cameraTrack);
      assert.strictEqual(videoTransceivers[1].sender.track, null);

      // Starting screen share again, then unchecking the preference stops camera immediately.
      const screenTrack2 = createEndableCameraTrack("screen-track-2");
      navigator.mediaDevices.getDisplayMedia = async () => ({
        ...createFakeCameraStream("screen-stream-2", screenTrack2),
        getAudioTracks: () => [],
      });
      await this.subject.toggleScreenShare();
      assert.true(this.subject.localCameraActive);
      assert.true(this.subject.localScreenActive);

      this.subject.toggleKeepCameraWhileScreenSharing();
      await waitUntil(() => !this.subject.localCameraActive);

      assert.false(
        this.subject.keepCameraWhileScreenSharing,
        "flips preference to false"
      );
      assert.strictEqual(
        localStorage.getItem("live_keep_camera_while_screen_sharing"),
        "false",
        "persists preference in localStorage"
      );
      assert.true(
        this.subject.localScreenActive,
        "keeps screen share active when turning off keep-camera"
      );
      assert.true(cameraTrack.stopped, "stops camera track immediately");
      assert.strictEqual(videoTransceivers[0].sender.track, null);
      assert.strictEqual(videoTransceivers[1].sender.track, screenTrack2);
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("a delayed ended event cannot stop a replacement screen share", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraTrack = createEndableCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    navigator.mediaDevices.getUserMedia = async (constraints) =>
      constraints?.video ? cameraStream : rawStream;
    const screenTrack = createFakeCameraTrack("screen-track");
    const screenStream = {
      ...createFakeCameraStream("screen-stream", screenTrack),
      getAudioTracks: () => [],
    };
    const originalGetDisplayMedia = navigator.mediaDevices.getDisplayMedia;
    navigator.mediaDevices.getDisplayMedia = async () => screenStream;

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();
      await this.subject.toggleScreenShare();

      cameraTrack.end();
      await wait(20);

      assert.strictEqual(
        this.subject.localVideoKind,
        "screen",
        "ignores an ended event from the replaced camera pipeline"
      );
      assert.false(
        screenTrack.stopped,
        "keeps the replacement screen track active"
      );
    } finally {
      if (originalGetDisplayMedia) {
        navigator.mediaDevices.getDisplayMedia = originalGetDisplayMedia;
      } else {
        delete navigator.mediaDevices.getDisplayMedia;
      }
      audioEnvironment.restore();
    }
  });

  test("a failed explicit camera start does not create a preference", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (constraints?.video) {
        throw new DOMException("Permission denied", "NotAllowedError");
      }
      return rawStream;
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();

      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        undefined,
        "keeps future calls camera-off after capture is denied"
      );
      assert.strictEqual(
        this.subject.connectionStateFor(1),
        "connected",
        "keeps the audio call connected"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a failed automatic camera restore stays silent", async function (assert) {
    setupCameraRoom(this);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (constraints?.video) {
        throw new DOMException("Camera unavailable", "NotFoundError");
      }
      return rawStream;
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await wait(20);

      const toasts = this.owner.lookup("service:toasts");
      assert.deepEqual(
        toasts.errors,
        [],
        "does not report a background capture failure as a user action"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a watched room restores the camera when its join finishes", async function (assert) {
    setupCameraRoom(this);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      cameraCaptures++;
      const track = createFakeCameraTrack("camera-track");
      return createFakeCameraStream("camera-stream", track);
    };

    try {
      this.subject.setWatching(1, true);
      await this.subject.join(this.room);
      await waitUntil(() => this.subject.localVideoKind === "camera");

      assert.strictEqual(
        cameraCaptures,
        1,
        "restores after joining a room whose page was already visible"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a camera click cancels an in-flight automatic restore", async function (assert) {
    setupCameraRoom(this);
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    const cameraGranted = deferred();
    const cameraTrack = createFakeCameraTrack("camera-track");
    const cameraStream = createFakeCameraStream("camera-stream", cameraTrack);
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }

      cameraCaptures++;
      return cameraGranted.promise;
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await waitUntil(() => cameraCaptures === 1);

      const toggle = this.subject.toggleCamera();
      cameraGranted.resolve(cameraStream);
      await toggle;

      assert.strictEqual(
        this.subject.localVideoKind,
        null,
        "keeps the camera off after the explicit click"
      );
      assert.true(
        cameraTrack.stopped,
        "releases the capture granted after cancellation"
      );
      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        undefined,
        "remembers the explicit camera-off choice"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("a remembered camera does not bypass room video permissions", async function (assert) {
    setupCameraRoom(this);
    this.room.video_enabled = false;
    this.keyValueStore.set({
      key: this.cameraPreferenceKey,
      value: "true",
    });

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });
    let cameraCaptures = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (constraints?.video) {
        cameraCaptures++;
      }
      return rawStream;
    };

    try {
      await this.subject.join(this.room);
      this.subject.setWatching(1, true);
      await wait(20);

      assert.strictEqual(
        cameraCaptures,
        0,
        "does not acquire video in a room where publishing is forbidden"
      );
      assert.strictEqual(
        this.keyValueStore.get(this.cameraPreferenceKey),
        "true",
        "preserves the preference for a later eligible room"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("setVideoInputDevice releases the live camera and retries when the hardware is busy", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });

    const frontTrack = createFakeCameraTrack("front-track");
    const frontStream = createFakeCameraStream("front-stream", frontTrack);
    const rearTrack = createFakeCameraTrack("rear-track");
    const rearStream = createFakeCameraStream("rear-stream", rearTrack);

    // Mimics a phone: the rear camera can't open until the front capture is
    // released.
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }
      if (constraints.video.deviceId?.exact === "rear") {
        if (!frontTrack.stopped) {
          throw new DOMException("busy", "NotReadableError");
        }
        return rearStream;
      }
      return frontStream;
    };

    try {
      await this.subject.join(this.room);
      await wait(50);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();

      assert.true(await this.subject.setVideoInputDevice("rear"));
      assert.strictEqual(
        this.subject.videoInputDeviceId,
        "rear",
        "the selection lands on the requested camera"
      );
      assert.true(
        frontTrack.stopped,
        "releases the current capture so the new camera can open"
      );
      assert.false(rearTrack.stopped, "keeps the new capture live");
      assert.strictEqual(
        this.subject.localVideoTrack?.id,
        "rear-track",
        "publishes the new camera's track"
      );
    } finally {
      audioEnvironment.restore();
      localStorage.removeItem("voice_video_input_device");
    }
  });

  test("setVideoInputDevice reacquires the previous camera when the retry also fails", async function (assert) {
    setupCameraRoom(this);

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });

    const frontTrack = createFakeCameraTrack("front-track");
    const frontStream = createFakeCameraStream("front-stream", frontTrack);
    const recoveredTrack = createFakeCameraTrack("recovered-track");
    const recoveredStream = createFakeCameraStream(
      "recovered-stream",
      recoveredTrack
    );

    let frontOpens = 0;
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.video) {
        return rawStream;
      }
      if (constraints.video.deviceId?.exact === "rear") {
        throw new DOMException("busy", "NotReadableError");
      }
      frontOpens += 1;
      return frontOpens === 1 ? frontStream : recoveredStream;
    };

    try {
      await this.subject.join(this.room);
      await wait(50);
      this.subject.setWatching(1, true);
      await this.subject.toggleCamera();

      assert.false(await this.subject.setVideoInputDevice("rear"));
      assert.strictEqual(
        this.subject.videoInputDeviceId,
        "system_default",
        "keeps the selection on the camera that is actually live"
      );
      assert.strictEqual(
        this.subject.localVideoKind,
        "camera",
        "the camera stays published"
      );
      assert.strictEqual(
        this.subject.localVideoTrack?.id,
        "recovered-track",
        "publishes a fresh capture of the previous camera, since the old one was released for the retry"
      );
    } finally {
      audioEnvironment.restore();
      localStorage.removeItem("voice_video_input_device");
    }
  });

  test("remote camera start exposes the negotiated video track without a refresh", async function (assert) {
    assert.timeout(2000);

    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.siteSettings.live_video_max_publishers = 8;

    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      {
        id: 2,
        role: "participant",
        is_video_on: false,
        is_screen_sharing: false,
      },
    ];

    const rawTrack = createFakeTrack("raw-track");
    const rawStream = createFakeStream("raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: rawStream,
    });

    try {
      await this.subject.join(this.room);
      await wait(50);

      assert.strictEqual(
        this.subject.remoteStreamFor(1, 2),
        undefined,
        "starts without a stored remote media stream when no track event has fired"
      );

      this.rooms.emit(1, {
        type: "participants",
        participants: [
          { id: this.currentUser.id, role: "participant" },
          {
            id: 2,
            role: "participant",
            is_video_on: true,
            is_screen_sharing: false,
            can_publish_video: true,
          },
        ],
      });

      await waitUntil(() => this.subject.remoteStreamFor(1, 2), 1000);

      assert.deepEqual(
        this.subject
          .remoteStreamFor(1, 2)
          .getVideoTracks()
          .map((track) => track.id),
        ["video-receiver-1"],
        "adds the already-negotiated remote video track when presence says the peer started publishing"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("videoAllowedIn denies a stage listener", function (assert) {
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "listener" },
      { id: 2, role: "speaker" },
    ];

    assert.false(
      this.subject.videoAllowedIn(this.room),
      "a stage listener cannot publish video"
    );
  });

  test("videoAllowedIn allows a stage speaker", function (assert) {
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "listener" },
    ];

    assert.true(
      this.subject.videoAllowedIn(this.room),
      "a stage speaker can publish video"
    );
  });

  test("videoAllowedIn allows a stage moderator", function (assert) {
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "moderator" },
      { id: 2, role: "listener" },
    ];

    assert.true(
      this.subject.videoAllowedIn(this.room),
      "a stage moderator can publish video"
    );
  });

  test("videoAllowedIn still requires the room's video flag for a stage speaker", function (assert) {
    this.room.video_allowed = true;
    this.room.video_enabled = false;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "speaker" },
      { id: 2, role: "listener" },
    ];

    assert.false(
      this.subject.videoAllowedIn(this.room),
      "the speaker role does not override a video-disabled room"
    );
  });

  test("videoAllowedIn does not role-gate open rooms", function (assert) {
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    assert.true(
      this.subject.videoAllowedIn(this.room),
      "open-room participants can publish video regardless of role"
    );
  });

  test("camera and screen sharing are allowed independently", function (assert) {
    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.video_allowed = true;
    this.room.screen_share_allowed = false;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    assert.true(
      this.subject.videoAllowedIn(this.room),
      "the camera follows its own server-granted right"
    );
    assert.false(
      this.subject.screenShareAllowedIn(this.room),
      "screen sharing follows its own server-granted right"
    );

    this.room.video_allowed = false;
    this.room.screen_share_allowed = true;

    assert.false(this.subject.videoAllowedIn(this.room), "camera revoked");
    assert.true(
      this.subject.screenShareAllowedIn(this.room),
      "screen sharing granted"
    );
  });

  test("a room with media disabled overrides both granted rights", function (assert) {
    this.room.room_type = "open";
    this.room.video_enabled = false;
    this.room.video_allowed = true;
    this.room.screen_share_allowed = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    assert.false(this.subject.videoAllowedIn(this.room));
    assert.false(this.subject.screenShareAllowedIn(this.room));
  });

  function createDeviceTrack(id, deviceId) {
    return {
      id,
      kind: "audio",
      enabled: true,
      stopped: false,
      stop() {
        this.stopped = true;
      },
      getSettings() {
        return { deviceId };
      },
    };
  }

  async function joinWithMic(context, rawStream) {
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    context.room.room_type = "open";
    context.room.membership.role_name = "participant";
    context.room.active_participants = [
      { id: context.currentUser.id, role: "participant" },
    ];
    await context.subject.join(context.room);
    return audioEnvironment;
  }

  test("setInputDevice opens the picked device with an exact constraint and swaps streams", async function (assert) {
    const oldTrack = createDeviceTrack("track-a", "mic-a");
    const audioEnvironment = await joinWithMic(
      this,
      createFakeStream("stream-a", oldTrack)
    );

    const newTrack = createDeviceTrack("track-b", "mic-b");
    const requests = [];
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      requests.push(constraints);
      return createFakeStream("stream-b", newTrack);
    };

    try {
      assert.true(await this.subject.setInputDevice("mic-b"));
      assert.deepEqual(
        requests[0].audio.deviceId,
        { exact: "mic-b" },
        "requires the picked device instead of treating it as a preference"
      );
      assert.true(oldTrack.stopped, "stops the replaced capture");
      assert.false(newTrack.stopped, "keeps the new capture live");
    } finally {
      audioEnvironment.restore();
      localStorage.removeItem("voice_audio_input_device");
    }
  });

  test("setInputDevice reverts and keeps the current capture when the device can't be opened", async function (assert) {
    const oldTrack = createDeviceTrack("track-a", "mic-a");
    const audioEnvironment = await joinWithMic(
      this,
      createFakeStream("stream-a", oldTrack)
    );

    navigator.mediaDevices.getUserMedia = async () => {
      throw new DOMException("busy", "NotReadableError");
    };

    try {
      assert.false(await this.subject.setInputDevice("mic-b"));
      assert.strictEqual(
        this.subject.inputDeviceId,
        "system_default",
        "keeps the selection on the device that is actually live"
      );
      assert.false(oldTrack.stopped, "the live capture is left untouched");
    } finally {
      audioEnvironment.restore();
      localStorage.removeItem("voice_audio_input_device");
    }
  });

  test("stage listener joins muted, ignores toggleMute, and undeafening never sends muted=false", async function (assert) {
    const muteRequests = [];
    const stageRoom = {
      id: 42,
      slug: "stage-test",
      name: "Stage Test",
      room_type: "stage",
      public: true,
      active_participants: [
        {
          id: this.currentUser.id,
          username: this.currentUser.username,
          role: "participant",
          is_muted: true,
        },
      ],
    };

    pretender.post("/live/rooms/42/join", () =>
      response({
        transport: "mesh",
        participant_session_id: "stage-session",
        ice: { iceServers: [] },
        room: stageRoom,
      })
    );
    pretender.post("/live/rooms/42/toggle_mute", (request) => {
      muteRequests.push(request.requestBody);
      return response(204, {});
    });
    pretender.delete("/live/rooms/42/leave", () => response(204, {}));

    this.owner.lookup("service:live-rooms").seedRoom(stageRoom);
    await this.subject.join(stageRoom);

    assert.false(
      this.subject.audioEnabled,
      "stage listener starts with audioEnabled false"
    );

    this.subject.toggleMute();
    assert.false(
      this.subject.audioEnabled,
      "toggleMute is a no-op for a stage listener"
    );
    assert.strictEqual(
      muteRequests.length,
      0,
      "toggleMute sends no server state request for a stage listener"
    );

    this.subject.toggleDeafen();
    this.subject.toggleDeafen();
    assert.false(this.subject.deafened, "undeafens locally");
    assert.false(
      this.subject.audioEnabled,
      "undeafening does not unmute a stage listener"
    );
    assert.strictEqual(muteRequests.length, 2, "sends both deafen transitions");
    assert.true(
      muteRequests.every((body) => body.includes("muted=true")),
      "every toggle_mute payload keeps muted=true for a stage listener"
    );
  });

  test("joins an open mesh room muted when microphone permission is denied and allows unmuting once granted", async function (assert) {
    assert.timeout(2000);

    const rawTrack = createFakeTrack("late-raw-track");
    const rawStream = createFakeStream("late-raw-stream", rawTrack);
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "late-processed-stream",
        createFakeTrack("late-processed-track")
      ),
    });

    let allowMic = false;
    navigator.mediaDevices.getUserMedia = async () => {
      if (!allowMic) {
        throw new DOMException("Permission denied", "NotAllowedError");
      }
      return rawStream;
    };

    const modalCalls = [];
    const modalService = this.owner.lookup("service:modal");
    const originalModalShow = modalService.show;
    modalService.show = async (component) => {
      modalCalls.push(component);
    };

    const muteRequests = [];
    const signalRequests = [];
    let leaveRequests = 0;

    this.currentUser.id = 50;
    this.room.room_type = "open";
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant", is_muted: false },
      { id: 2, role: "participant", is_muted: false },
    ];

    pretender.post("/live/rooms/1/toggle_mute", (request) => {
      muteRequests.push(request.requestBody);
      return response(204, {});
    });
    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(...signalsFrom(request));
      return response({});
    });
    pretender.delete("/live/rooms/1/leave", () => {
      leaveRequests++;
      return response(204, {});
    });

    try {
      await this.subject.join(this.room);

      assert.strictEqual(
        leaveRequests,
        0,
        "does not leave the room when microphone permission is denied"
      );
      assert.strictEqual(
        this.subject.connectionStateFor(1),
        "connected",
        "connects to the room without a microphone"
      );
      assert.strictEqual(this.subject.activeRoomId, 1, "sets the active room");
      assert.strictEqual(
        this.subject.localStream,
        null,
        "has no local microphone stream"
      );
      assert.false(this.subject.audioEnabled, "starts muted");
      assert.strictEqual(
        modalCalls.length,
        0,
        "does not block joining with the permission help modal"
      );

      const toasts = this.owner.lookup("service:toasts");
      assert.strictEqual(
        toasts.errors.length,
        0,
        "does not show an error toast on join"
      );
      assert.strictEqual(
        toasts.defaults.length,
        1,
        "shows a non-blocking listen-only notice on join"
      );
      assert.strictEqual(
        toasts.defaults[0].data.message,
        i18n("live.room.joined_without_mic_permission")
      );
      assert.true(
        muteRequests.some((body) => body.includes("muted=true")),
        "reports muted=true to the server on join"
      );

      // Receives and plays remote speaker audio while mic-less.
      const pc = await answerRemoteOffer(this, 2);
      const remoteTrack = createFakeTrack("peer-2-mic");
      pc.ontrack({
        streams: [createFakeStream("peer-2-stream", remoteTrack)],
        track: remoteTrack,
      });
      await wait(10);
      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "peer-2-mic")
          ),
        "receives remote peer audio while joined without a mic"
      );

      // Deafen + undeafen keeps the user muted.
      this.subject.toggleDeafen();
      this.subject.toggleDeafen();
      assert.false(this.subject.deafened, "undeafens locally");
      assert.false(
        this.subject.audioEnabled,
        "undeafening does not unmute without a microphone"
      );

      // Clicking unmute while permission is still denied opens the help modal
      // and leaves the peer connection and remote stream intact.
      const pcsBeforeUnmute = FakeRTCPeerConnection.created;
      await this.subject.toggleMute();
      assert.strictEqual(
        modalCalls.length,
        1,
        "opens the permission help modal when explicitly unmuting while blocked"
      );
      assert.false(this.subject.audioEnabled, "remains muted");
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        pcsBeforeUnmute,
        "does not tear down peers when unmute capture fails"
      );
      assert.true(
        this.subject
          .remoteStreamsFor(1)
          .some((stream) =>
            stream.getTracks().some((track) => track.id === "peer-2-mic")
          ),
        "keeps remote peer audio playing after a failed unmute attempt"
      );

      // Once permission is granted, clicking unmute captures the mic and
      // sends it over the existing connection, which keeps its data channel.
      allowMic = true;
      muteRequests.length = 0;
      signalRequests.length = 0;

      await this.subject.toggleMute();

      assert.true(this.subject.audioEnabled, "unmutes once the mic is granted");
      assert.notStrictEqual(
        this.subject.localStream,
        null,
        "stores the newly acquired microphone stream"
      );
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        pcsBeforeUnmute,
        "keeps the existing peer connection"
      );
      assert.false(
        signalRequests.some((s) => s.type === "offer"),
        "does not renegotiate"
      );
      assert.strictEqual(
        pc.transceivers[0].sender.track,
        this.subject.localStream.getAudioTracks()[0],
        "attaches the microphone to the idle microphone sender"
      );
      assert.true(
        muteRequests.some((body) => body.includes("muted=false")),
        "broadcasts muted=false to the server"
      );
    } finally {
      modalService.show = originalModalShow;
      audioEnvironment.restore();
    }
  });

  test("joins an open mesh room muted when no microphone device is available", async function (assert) {
    assert.timeout(2000);

    const rawStream = createFakeStream(
      "unused-raw",
      createFakeTrack("unused-raw-track")
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "unused-proc",
        createFakeTrack("unused-proc-track")
      ),
    });

    navigator.mediaDevices.getUserMedia = async () => {
      throw new DOMException("Requested device not found", "NotFoundError");
    };

    const modalCalls = [];
    const modalService = this.owner.lookup("service:modal");
    const originalModalShow = modalService.show;
    modalService.show = async (component) => {
      modalCalls.push(component);
    };

    this.room.room_type = "open";
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant", is_muted: false },
      { id: 2, role: "participant", is_muted: false },
    ];

    try {
      await this.subject.join(this.room);

      assert.strictEqual(
        this.subject.connectionStateFor(1),
        "connected",
        "joins the room even when no microphone hardware exists"
      );
      assert.false(this.subject.audioEnabled, "starts muted");

      const toasts = this.owner.lookup("service:toasts");
      assert.strictEqual(
        toasts.defaults[0]?.data?.message,
        i18n("live.room.joined_without_mic"),
        "shows the missing-microphone listen-only notice"
      );
      assert.strictEqual(
        toasts.errors.length,
        0,
        "does not show an error toast on join"
      );

      // Explicitly unmuting without hardware shows the mic_unavailable error
      // toast without leaving the room.
      await this.subject.toggleMute();
      assert.strictEqual(
        modalCalls.length,
        0,
        "does not show the permission modal for missing hardware"
      );
      assert.strictEqual(
        toasts.errors[0]?.data?.message,
        i18n("live.room.mic_unavailable"),
        "explains that no microphone could be accessed on explicit unmute"
      );
      assert.strictEqual(
        this.subject.connectionStateFor(1),
        "connected",
        "stays connected to the room"
      );
    } finally {
      modalService.show = originalModalShow;
      audioEnvironment.restore();
    }
  });

  test("activeRemoteScreenAudioStreams hides pre-negotiated idle screen audio in mesh rooms until screen sharing begins", async function (assert) {
    assert.timeout(2000);

    const rawStream = createFakeStream("raw-stream", createFakeTrack("raw"));
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed")
      ),
    });

    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      {
        id: 2,
        role: "participant",
        is_screen_sharing: false,
        can_publish_video: true,
        can_screen_share: true,
      },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      const pc = await answerRemoteOffer(this, 2);
      const screenAudioTrack = createFakeTrack("screen-audio-2", "audio");
      pc.ontrack({ streams: [], track: screenAudioTrack });
      await wait(10);

      assert.strictEqual(
        this.subject.remoteScreenAudioStreams.length,
        1,
        "registers the pre-negotiated screen audio track"
      );
      assert.strictEqual(
        this.subject.activeRemoteScreenAudioStreams.length,
        0,
        "does not expose idle screen audio before the peer shares their screen"
      );

      this.rooms.emit(1, {
        type: "participants",
        participants: [
          { id: this.currentUser.id, role: "participant" },
          {
            id: 2,
            role: "participant",
            is_screen_sharing: true,
            can_publish_video: true,
            can_screen_share: true,
          },
        ],
      });
      await wait(10);

      assert.strictEqual(
        this.subject.activeRemoteScreenAudioStreams.length,
        1,
        "exposes screen audio once the peer is actively screen sharing"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("monitors remote peer microphone without createMediaStreamSource when receiver exposes getSynchronizationSources", async function (assert) {
    assert.timeout(2000);

    const rawStream = createFakeStream("raw-stream", createFakeTrack("raw"));
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed")
      ),
    });

    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    try {
      await this.subject.join(this.room);
      await wait(50);

      audioEnvironment.sourceStreams.length = 0;

      const pc = await answerRemoteOffer(this, 2);
      const remoteTrack = createFakeTrack("peer-2-mic");
      const remoteStream = createFakeStream("peer-2-stream", remoteTrack);

      pc.ontrack({
        streams: [remoteStream],
        track: remoteTrack,
        receiver: {
          getSynchronizationSources: () => [
            { audioLevel: 0.1, timestamp: 1000, rtpTimestamp: 4800 },
          ],
        },
      });
      await wait(10);

      assert.strictEqual(
        audioEnvironment.sourceStreams.length,
        0,
        "does not route remote WebRTC playback streams through AudioContext"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("join coalesces multiple queued offers from a peer during slow microphone acquisition", async function (assert) {
    assert.timeout(2000);

    const rawStream = createFakeStream(
      "raw-stream",
      createFakeTrack("raw-track")
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const micGranted = deferred();
    const signalRequests = [];
    navigator.mediaDevices.getUserMedia = () =>
      micGranted.promise.then(() => rawStream);

    this.currentUser.id = 2;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 50, role: "participant" },
    ];

    pretender.post("/live/rooms/1/signal", (request) => {
      signalRequests.push(...signalsFrom(request));
      return response({});
    });

    try {
      const join = this.subject.join(this.room);
      await wait(20);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: { type: "offer", sdp: "v=0\r\na=ice-ufrag:stale1\r\n" },
      });
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: {
          type: "candidate",
          candidate: {
            candidate: "candidate:1 1 UDP 1 192.0.2.1 1000 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
            usernameFragment: "stale1",
          },
        },
      });
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: { type: "offer", sdp: "v=0\r\na=ice-ufrag:fresh2\r\n" },
      });
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: {
          type: "candidate",
          candidate: {
            candidate: "candidate:2 1 UDP 1 192.0.2.2 2000 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
            usernameFragment: "fresh2",
          },
        },
      });

      micGranted.resolve();
      await join;
      await waitUntil(() => signalRequests.length >= 1, 1000);
      await wait(50);

      assert.strictEqual(
        signalRequests.length,
        1,
        "sends only one answer for the final coalesced offer"
      );
      assert.strictEqual(signalRequests[0].type, "answer");
      assert.strictEqual(FakeRTCPeerConnection.created, 1);
      const pc = FakeRTCPeerConnection.instances[0];
      assert.true(
        pc.remoteDescription.sdp.includes("a=ice-ufrag:fresh2"),
        "applies the latest offer SDP"
      );
      assert.deepEqual(
        pc.addedCandidates.map((c) => c.usernameFragment),
        ["fresh2"],
        "drops stale-ufrag candidates from the superseded offer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("serializes live MessageBus signals behind queued join replay", async function (assert) {
    assert.timeout(2000);

    const rawStream = createFakeStream(
      "raw-stream",
      createFakeTrack("raw-track")
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });
    const micGranted = deferred();
    const replayGate = deferred();
    const order = [];
    navigator.mediaDevices.getUserMedia = () =>
      micGranted.promise.then(() => rawStream);

    const originalSetRemoteDescription =
      FakeRTCPeerConnection.prototype.setRemoteDescription;
    const originalCreateAnswer = FakeRTCPeerConnection.prototype.createAnswer;
    const originalAddIceCandidate =
      FakeRTCPeerConnection.prototype.addIceCandidate;

    FakeRTCPeerConnection.prototype.setRemoteDescription = async function (
      description
    ) {
      order.push("replay:setRemoteDescription");
      await replayGate.promise;
      return originalSetRemoteDescription.call(this, description);
    };
    FakeRTCPeerConnection.prototype.createAnswer = async function () {
      order.push("replay:createAnswer");
      return originalCreateAnswer.call(this);
    };
    FakeRTCPeerConnection.prototype.addIceCandidate = async function (
      candidate
    ) {
      order.push("live:addIceCandidate");
      return originalAddIceCandidate.call(this, candidate);
    };

    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant" },
    ];

    try {
      const join = this.subject.join(this.room);
      await wait(20);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: { type: "offer", sdp: "v=0\r\na=ice-ufrag:u1\r\n" },
      });

      micGranted.resolve();
      await waitUntil(
        () => order.includes("replay:setRemoteDescription"),
        1000
      );

      // Emit a live MessageBus signal while join is mid-replay inside the queue.
      this.rooms.emit(1, {
        type: "signal",
        sender_id: 2,
        data: {
          type: "candidate",
          candidate: {
            candidate: "candidate:1 1 UDP 1 192.0.2.1 1000 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
          },
        },
      });
      await wait(30);

      assert.deepEqual(
        order,
        ["replay:setRemoteDescription"],
        "defers the live signal until queued join replay completes"
      );

      replayGate.resolve();
      await join;
      await waitUntil(() => order.includes("live:addIceCandidate"), 1000);

      assert.deepEqual(
        order,
        [
          "replay:setRemoteDescription",
          "replay:createAnswer",
          "live:addIceCandidate",
        ],
        "processes the live signal strictly after join replay completes"
      );
    } finally {
      FakeRTCPeerConnection.prototype.setRemoteDescription =
        originalSetRemoteDescription;
      FakeRTCPeerConnection.prototype.createAnswer = originalCreateAnswer;
      FakeRTCPeerConnection.prototype.addIceCandidate = originalAddIceCandidate;
      audioEnvironment.restore();
    }
  });

  test("bare candidates keep pending restarts alive and newer-ufrag stable answers trigger a restart", async function (assert) {
    assert.timeout(3000);

    const rawStream = createFakeStream(
      "raw-stream",
      createFakeTrack("raw-track")
    );
    const audioEnvironment = installFakeAudioEnvironment({
      rawStream,
      processedStream: createFakeStream(
        "processed-stream",
        createFakeTrack("processed-track")
      ),
    });

    setPeerTimingForTesting({
      ...SAFE_PEER_TIMING,
      restartImmediateDelayMs: 30,
      restartDisconnectedDelayMs: 120,
    });

    this.currentUser.id = 2;
    this.room.room_type = "open";
    this.room.membership.role_name = "participant";
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 50, role: "participant" },
    ];

    try {
      await this.subject.join(this.room);
      await waitUntil(() => FakeRTCPeerConnection.instances.length >= 1, 1000);

      const pc1 = FakeRTCPeerConnection.instances[0];
      await waitUntil(() => pc1.signalingState === "have-local-offer", 1000);

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: { type: "answer", sdp: "v=0\r\na=ice-ufrag:u1\r\n" },
      });
      await waitUntil(() => pc1.signalingState === "stable", 1000);

      pc1.connectionState = "disconnected";
      pc1.onconnectionstatechange();

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: {
          type: "candidate",
          candidate: {
            candidate: "candidate:1 1 UDP 1 192.0.2.1 1000 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
          },
        },
      });

      await waitUntil(() => FakeRTCPeerConnection.created >= 2, 1000);
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        2,
        "bare candidate does not cancel a scheduled peer restart"
      );

      const pc2 = FakeRTCPeerConnection.instances[1];
      pc2.signalingState = "stable";
      pc2.connectionState = "connecting";
      pc2.remoteDescription = {
        type: "answer",
        sdp: "v=0\r\na=ice-ufrag:u1\r\n",
      };

      this.rooms.emit(1, {
        type: "signal",
        sender_id: 50,
        data: { type: "answer", sdp: "v=0\r\na=ice-ufrag:u2\r\n" },
      });

      await waitUntil(() => FakeRTCPeerConnection.created >= 3, 1000);
      assert.strictEqual(
        FakeRTCPeerConnection.created,
        3,
        "answer with a mismatched ufrag in stable non-connected state restarts the peer"
      );
    } finally {
      audioEnvironment.restore();
    }
  });

  test("attachStream and attachVideoStream rebind srcObject only when a matching track kind changes", function (assert) {
    const trackElement = () => {
      let current = null;
      const assignments = [];
      let playCalls = 0;
      return {
        assignments,
        get playCalls() {
          return playCalls;
        },
        get srcObject() {
          return current;
        },
        set srcObject(value) {
          current = value;
          assignments.push(value);
        },
        play() {
          playCalls++;
          return Promise.resolve();
        },
      };
    };

    const stream = new globalThis.MediaStream();
    const audioEl = trackElement();
    const videoEl = trackElement();

    this.subject.attachStream(stream, audioEl);
    this.subject.attachVideoStream(stream, videoEl);

    assert.deepEqual(audioEl.assignments, [stream]);
    assert.deepEqual(videoEl.assignments, [stream]);
    assert.strictEqual(audioEl.playCalls, 1);
    assert.strictEqual(videoEl.playCalls, 1);

    // Adding a video track triggers rebind on <video>, leaves <audio> alone.
    stream.addTrack(createFakeTrack("video-1", "video"));
    this.subject.attachStream(stream, audioEl);
    this.subject.attachVideoStream(stream, videoEl);

    assert.deepEqual(
      audioEl.assignments,
      [stream],
      "does not rebind audio element when a video track is added"
    );
    assert.deepEqual(
      videoEl.assignments,
      [stream, null, stream],
      "rebinds video element when a video track is added to an existing stream"
    );

    // Adding an audio track triggers rebind on <audio>, leaves <video> alone.
    stream.addTrack(createFakeTrack("audio-1", "audio"));
    this.subject.attachStream(stream, audioEl);
    this.subject.attachVideoStream(stream, videoEl);

    assert.deepEqual(
      audioEl.assignments,
      [stream, null, stream],
      "rebinds audio element when an audio track is added to an existing stream"
    );
    assert.strictEqual(
      videoEl.assignments.length,
      3,
      "does not rebind video element when an audio track is added"
    );
  });

  test("canToggleMute reflects active room, PTT state, and stage role", async function (assert) {
    assert.false(
      this.subject.canToggleMute,
      "is false when not connected to a room"
    );

    this.room.room_type = "open";
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    try {
      await this.subject.join(this.room);
      assert.true(
        this.subject.canToggleMute,
        "is true in an open room with Push to Talk disabled"
      );

      this.subject.enablePtt();
      assert.false(
        this.subject.canToggleMute,
        "is false while Push to Talk is enabled"
      );

      this.subject.disablePtt();
      assert.true(
        this.subject.canToggleMute,
        "is true again after Push to Talk is disabled"
      );

      this.subject.leave(this.room, { keepLocalStream: true });

      this.room.room_type = "stage";
      this.room.membership = { role_name: "listener" };
      this.room.active_participants = [
        { id: this.currentUser.id, role: "listener" },
      ];

      await this.subject.join(this.room);
      assert.false(
        this.subject.canToggleMute,
        "is false for a listener in a stage room"
      );
    } finally {
      this.subject.disablePtt();
      localStorage.removeItem("voice_ptt_enabled");
    }
  });

  test("canToggleCamera reflects browser camera permission, active room, video permissions, publisher limit, and stage role", async function (assert) {
    pretender.post("/live/rooms/1/state", () => response({}));

    const listeners = new Set();
    const fakeStatus = {
      state: "prompt",
      addEventListener(type, fn) {
        if (type === "change") {
          listeners.add(fn);
        }
      },
      removeEventListener(type, fn) {
        if (type === "change") {
          listeners.delete(fn);
        }
      },
      setState(nextState) {
        this.state = nextState;
        listeners.forEach((fn) => fn());
      },
    };
    const queryStub = sinon
      .stub(navigator.permissions, "query")
      .resolves(fakeStatus);

    const cameraTrack = {
      id: "camera-track",
      kind: "video",
      enabled: true,
      contentHint: "",
      stop() {},
      addEventListener() {},
    };
    const cameraStream = {
      id: "camera-stream",
      getTracks: () => [cameraTrack],
      getVideoTracks: () => [cameraTrack],
    };
    sinon
      .stub(navigator.mediaDevices, "getUserMedia")
      .callsFake(async (constraints) => {
        if (constraints?.video) {
          return cameraStream;
        }
        throw new DOMException("Permission denied", "NotAllowedError");
      });

    assert.false(
      this.subject.canToggleCamera,
      "is false when not connected to a room"
    );

    this.siteSettings.live_video_max_publishers = 1;
    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.video_allowed = true;
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    await this.subject.join(this.room);
    await waitUntil(() => queryStub.calledOnce);
    await wait(0);

    assert.false(
      this.subject.canToggleCamera,
      "is false when browser camera permission is prompt"
    );

    await this.subject.toggleCamera();
    assert.strictEqual(
      this.subject.localVideoKind,
      "camera",
      "activates the camera directly while permission state stays prompt"
    );
    assert.false(
      this.subject.cameraPermissionGranted,
      "does not treat a one-time capture as an ongoing grant"
    );
    assert.true(
      this.subject.canToggleCamera,
      "allows turning off an active camera while permission state stays prompt"
    );

    await this.subject.toggleCamera();
    assert.strictEqual(
      this.subject.localVideoKind,
      null,
      "stops the active camera"
    );
    assert.false(
      this.subject.canToggleCamera,
      "returns to false after stopping when permission state is still prompt"
    );

    fakeStatus.setState("denied");
    assert.false(
      this.subject.canToggleCamera,
      "is false when browser camera permission is denied"
    );

    fakeStatus.setState("granted");
    assert.true(
      this.subject.canToggleCamera,
      "is true once browser camera permission is granted"
    );

    this.room.video_allowed = false;
    assert.false(
      this.subject.canToggleCamera,
      "is false when video_allowed is false"
    );

    this.room.video_enabled = false;
    this.room.video_allowed = true;
    assert.false(
      this.subject.canToggleCamera,
      "is false when room video_enabled is false"
    );

    this.room.video_enabled = true;
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
      { id: 2, role: "participant", is_video_on: true },
    ];
    assert.false(
      this.subject.canToggleCamera,
      "is false when publisher limit is reached while camera is off"
    );

    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    await this.subject.toggleCamera();
    assert.strictEqual(
      this.subject.localVideoKind,
      "camera",
      "activates the camera"
    );

    fakeStatus.setState("denied");
    assert.true(
      this.subject.canToggleCamera,
      "keeps canToggleCamera true so an active camera can still be turned off"
    );

    await this.subject.toggleCamera();
    assert.strictEqual(
      this.subject.localVideoKind,
      null,
      "stops the active camera"
    );
    assert.false(
      this.subject.canToggleCamera,
      "becomes false after stopping the camera while permission is denied"
    );

    fakeStatus.setState("granted");
    this.subject.leave(this.room, { keepLocalStream: true });

    this.room.room_type = "stage";
    this.room.membership = { role_name: "listener" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "listener" },
    ];

    await this.subject.join(this.room);
    assert.false(
      this.subject.canToggleCamera,
      "is false for a listener in a stage room"
    );

    assert.strictEqual(
      listeners.size,
      1,
      "keeps a single permission status listener attached"
    );
    this.subject.leave(this.room, { keepLocalStream: true });
    this.subject.willDestroy();
    assert.strictEqual(
      listeners.size,
      0,
      "detaches the permission status listener on destroy"
    );
  });

  test("canToggleCamera requires observable permission to start camera when Permissions.query rejects, while still stopping an active camera", async function (assert) {
    pretender.post("/live/rooms/1/state", () => response({}));

    const queryStub = sinon
      .stub(navigator.permissions, "query")
      .rejects(new TypeError("not supported"));
    sinon
      .stub(navigator.mediaDevices, "enumerateDevices")
      .resolves([
        { kind: "videoinput", deviceId: "cam-1", label: "Built-in Camera" },
      ]);

    const cameraTrack = {
      id: "camera-track",
      kind: "video",
      enabled: true,
      contentHint: "",
      stop() {},
      addEventListener() {},
    };
    const cameraStream = {
      id: "camera-stream",
      getTracks: () => [cameraTrack],
      getVideoTracks: () => [cameraTrack],
    };
    sinon
      .stub(navigator.mediaDevices, "getUserMedia")
      .callsFake(async (constraints) => {
        if (constraints?.video) {
          return cameraStream;
        }
        throw new DOMException("Permission denied", "NotAllowedError");
      });

    this.siteSettings.live_video_max_publishers = 1;
    this.room.room_type = "open";
    this.room.video_enabled = true;
    this.room.video_allowed = true;
    this.room.membership = { role_name: "participant" };
    this.room.active_participants = [
      { id: this.currentUser.id, role: "participant" },
    ];

    await this.subject.join(this.room);
    await waitUntil(() => queryStub.calledOnce);
    await wait(0);

    assert.false(
      this.subject.cameraPermissionGranted,
      "does not infer granted permission from device labels"
    );
    assert.false(
      this.subject.canToggleCamera,
      "keeps canToggleCamera false when permission cannot be observed"
    );

    await this.subject.toggleCamera();
    assert.strictEqual(this.subject.localVideoKind, "camera");
    assert.false(
      this.subject.cameraPermissionGranted,
      "does not latch permission after capture when Permissions.query is unsupported"
    );
    assert.true(
      this.subject.canToggleCamera,
      "allows stopping an active camera when Permissions.query is unsupported"
    );

    await this.subject.toggleCamera();
    assert.strictEqual(this.subject.localVideoKind, null);
    assert.false(
      this.subject.canToggleCamera,
      "returns to false after stopping the camera"
    );
  });
});
