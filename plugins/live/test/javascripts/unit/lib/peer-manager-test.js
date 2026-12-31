import { module, test } from "qunit";
import PeerManager, {
  setPeerTimingForTesting,
} from "discourse/plugins/live/discourse/lib/live/peer-manager";

class FakeRTCPeerConnection {
  signalingState = "stable";
  connectionState = "new";
  iceConnectionState = "new";
  iceGatheringState = "new";
  localDescription = null;
  #senders = [];
  #transceivers = [];

  constructor() {}

  createDataChannel(label, options) {
    return { label, ...options };
  }

  addTrack(track) {
    const sender = { track };
    this.#senders.push(sender);
    return sender;
  }

  addTransceiver(kind, options = {}) {
    const sender = {
      track: null,
      async replaceTrack(newTrack) {
        this.track = newTrack;
      },
    };
    const transceiver = {
      mid: null,
      direction: options.direction ?? "sendrecv",
      sender,
      receiver: { track: { kind } },
    };
    this.#transceivers.push(transceiver);
    this.#senders.push(sender);
    return transceiver;
  }

  getTransceivers() {
    return this.#transceivers;
  }

  getSenders() {
    return this.#senders;
  }

  async createOffer() {
    return { type: "offer", sdp: "fake-offer" };
  }

  async setLocalDescription(description) {
    this.localDescription = description;
  }

  close() {
    this.connectionState = "closed";
  }
}

module("Live | Unit | Lib | peer-manager", function (hooks) {
  hooks.beforeEach(function () {
    this.originalRTCPeerConnection = globalThis.RTCPeerConnection;
    globalThis.RTCPeerConnection = FakeRTCPeerConnection;
  });

  hooks.afterEach(function () {
    setPeerTimingForTesting(null);
    this.manager?.destroyAll();
    globalThis.RTCPeerConnection = this.originalRTCPeerConnection;
  });

  test("pre-negotiates a reliable ordered file channel during initial setup", async function (assert) {
    let channel;
    this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: async () => {},
      flushQueuedSignals: async () => {},
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
      onFileChannel: (roomId, userId, value) => {
        assert.strictEqual(roomId, 1);
        assert.strictEqual(userId, 2);
        channel = value;
      },
    });
    await this.manager.create(1, 2);
    assert.deepEqual(
      channel,
      {
        label: "live-file-transfer",
        negotiated: true,
        id: 0,
        ordered: true,
      },
      "no maxRetransmits or maxPacketLifeTime: reliable delivery"
    );
  });

  test("does not keep a restarted peer when the room becomes ineligible mid-restart", async function (assert) {
    let shouldRestart = true;
    let sentSignals = 0;

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: () => {
        sentSignals++;
        return Promise.resolve();
      },
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
      shouldRestartPeer: () => shouldRestart,
    }));

    await manager.create(1, 2);
    assert.true(manager.has(1, 2), "creates the initial peer");

    const restart = manager.restart(1, 2);
    shouldRestart = false;
    await restart;

    assert.false(
      manager.has(1, 2),
      "does not keep a recreated peer when restart is no longer allowed"
    );
    assert.strictEqual(sentSignals, 0, "does not emit a new offer");
  });

  test("alignVideoTransceiverForAnswer makes the negotiated transceiver sendable and migrates the orphaned track", async function (assert) {
    const makeSender = (track = null) => ({
      track,
      async replaceTrack(newTrack) {
        this.track = newTrack;
      },
    });

    const cameraTrack = { id: "camera", kind: "video" };
    const orphan = {
      mid: null,
      direction: "sendrecv",
      sender: makeSender(cameraTrack),
      receiver: { track: { kind: "video" } },
    };
    const associated = {
      mid: "1",
      direction: "recvonly",
      sender: makeSender(),
      receiver: { track: { kind: "video" } },
    };
    const pc = {
      getTransceivers() {
        return [orphan, associated];
      },
    };

    PeerManager.alignVideoTransceiverForAnswer(pc);
    await Promise.resolve();

    assert.strictEqual(
      associated.direction,
      "sendrecv",
      "flips the negotiated transceiver to sendrecv before the answer"
    );
    assert.strictEqual(
      associated.sender.track,
      cameraTrack,
      "moves the camera track onto the negotiated transceiver"
    );
    assert.strictEqual(
      orphan.sender.track,
      null,
      "detaches the camera track from the orphaned transceiver"
    );
    assert.strictEqual(
      PeerManager.videoTransceiverFor(pc),
      associated,
      "videoTransceiverFor prefers the negotiated transceiver"
    );
  });

  test("alignScreenAudioTransceiverForAnswer adopts the negotiated m-line and migrates the orphaned track", async function (assert) {
    const screenAudioTrack = { id: "screen-audio", kind: "audio" };

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      getLocalScreenAudioTrack: () => screenAudioTrack,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    await Promise.resolve();

    const preAllocated = PeerManager.screenAudioTransceiverFor(pc);
    assert.strictEqual(
      preAllocated.sender.track,
      screenAudioTrack,
      "attaches the local screen audio track at peer setup"
    );

    // Simulate applying a remote offer: fresh recvonly transceivers appear
    // for each m-line the pre-allocated ones couldn't be reused for.
    const makeSender = (track = null) => ({
      track,
      async replaceTrack(newTrack) {
        this.track = newTrack;
      },
    });
    const micTransceiver = {
      mid: "0",
      direction: "recvonly",
      sender: makeSender(),
      receiver: { track: { kind: "audio" } },
    };
    const negotiated = {
      mid: "2",
      direction: "recvonly",
      sender: makeSender(),
      receiver: { track: { kind: "audio" } },
    };
    pc.getTransceivers().push(micTransceiver, negotiated);

    PeerManager.alignScreenAudioTransceiverForAnswer(pc);
    await Promise.resolve();

    assert.strictEqual(
      negotiated.direction,
      "sendrecv",
      "flips the negotiated transceiver to sendrecv before the answer"
    );
    assert.strictEqual(
      negotiated.sender.track,
      screenAudioTrack,
      "moves the screen audio track onto the negotiated transceiver"
    );
    assert.strictEqual(
      preAllocated.sender.track,
      null,
      "detaches the track from the orphaned transceiver"
    );
    assert.strictEqual(
      micTransceiver.direction,
      "recvonly",
      "leaves the mic m-line alone"
    );
    assert.strictEqual(
      PeerManager.screenAudioTransceiverFor(pc),
      negotiated,
      "screenAudioTransceiverFor returns the negotiated transceiver"
    );
  });

  test("alignScreenAudioTransceiverForAnswer leaves single-audio offers from older clients alone", async function (assert) {
    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    const preAllocated = PeerManager.screenAudioTransceiverFor(pc);

    const micTransceiver = {
      mid: "0",
      direction: "recvonly",
      sender: { track: null },
      receiver: { track: { kind: "audio" } },
    };
    pc.getTransceivers().push(micTransceiver);

    PeerManager.alignScreenAudioTransceiverForAnswer(pc);

    assert.strictEqual(
      micTransceiver.direction,
      "recvonly",
      "does not adopt the mic m-line as the screen audio slot"
    );
    assert.strictEqual(
      PeerManager.screenAudioTransceiverFor(pc),
      preAllocated,
      "keeps the pre-allocated transceiver as the screen audio slot"
    );
  });

  test("alignScreenVideoTransceiverForAnswer adopts the second video m-line and migrates the orphaned screen track", async function (assert) {
    const cameraTrack = { id: "camera", kind: "video" };
    const screenTrack = { id: "screen", kind: "video" };

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      getLocalVideoTrack: () => cameraTrack,
      getLocalScreenVideoTrack: () => screenTrack,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    await Promise.resolve();

    const preAllocatedCamera = PeerManager.videoTransceiverFor(pc);
    const preAllocatedScreen = PeerManager.screenVideoTransceiverFor(pc);
    assert.strictEqual(
      preAllocatedCamera.sender.track,
      cameraTrack,
      "attaches local camera track to the camera slot"
    );
    assert.strictEqual(
      preAllocatedScreen.sender.track,
      screenTrack,
      "attaches local screen track to the screen slot"
    );

    const makeSender = (track = null) => ({
      track,
      async replaceTrack(newTrack) {
        this.track = newTrack;
      },
    });
    const negotiatedCamera = {
      mid: "1",
      direction: "recvonly",
      sender: makeSender(),
      receiver: { track: { id: "remote-cam", kind: "video" } },
    };
    const negotiatedScreen = {
      mid: "3",
      direction: "recvonly",
      sender: makeSender(),
      receiver: { track: { id: "remote-screen", kind: "video" } },
    };
    pc.getTransceivers().push(negotiatedCamera, negotiatedScreen);

    assert.strictEqual(
      PeerManager.videoKindForTransceiver(pc, negotiatedCamera),
      "camera",
      "classifies first associated video m-line as camera before alignment"
    );
    assert.strictEqual(
      PeerManager.videoKindForTransceiver(pc, negotiatedScreen),
      "screen",
      "classifies second associated video m-line as screen before alignment"
    );

    PeerManager.alignVideoTransceiverForAnswer(pc);
    PeerManager.alignScreenVideoTransceiverForAnswer(pc);
    await Promise.resolve();

    assert.strictEqual(negotiatedCamera.direction, "sendrecv");
    assert.strictEqual(negotiatedCamera.sender.track, cameraTrack);
    assert.strictEqual(preAllocatedCamera.sender.track, null);
    assert.strictEqual(PeerManager.videoTransceiverFor(pc), negotiatedCamera);

    assert.strictEqual(negotiatedScreen.direction, "sendrecv");
    assert.strictEqual(negotiatedScreen.sender.track, screenTrack);
    assert.strictEqual(preAllocatedScreen.sender.track, null);
    assert.strictEqual(
      PeerManager.screenVideoTransceiverFor(pc),
      negotiatedScreen
    );
    assert.true(
      PeerManager.hasNegotiatedScreenVideo(pc),
      "recognizes the negotiated screen video slot"
    );
  });

  test("alignScreenVideoTransceiverForAnswer leaves single-video offers from older clients alone", async function (assert) {
    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    const preAllocatedScreen = PeerManager.screenVideoTransceiverFor(pc);

    const negotiatedCamera = {
      mid: "1",
      direction: "recvonly",
      sender: { track: null, async replaceTrack() {} },
      receiver: { track: { id: "remote-cam", kind: "video" } },
    };
    pc.getTransceivers().push(negotiatedCamera);

    PeerManager.alignVideoTransceiverForAnswer(pc);
    PeerManager.alignScreenVideoTransceiverForAnswer(pc);

    assert.strictEqual(
      PeerManager.screenVideoTransceiverFor(pc),
      preAllocatedScreen,
      "keeps the pre-allocated transceiver unassociated"
    );
    assert.false(
      PeerManager.hasNegotiatedScreenVideo(pc),
      "reports that the older peer did not negotiate a dedicated screen slot"
    );
  });

  test("diagnosticsFor reports ICE candidate errors for the current connection", async function (assert) {
    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    pc.onicecandidateerror({
      url: "turn:turn.example.com:3478",
      errorCode: 401,
      errorText: "Unauthorized",
    });
    manager.queuePendingCandidate(1, 2, { candidate: "x" });

    const diagnostics = manager.diagnosticsFor(1, 2);

    assert.strictEqual(diagnostics.restartAttempts, 0);
    assert.strictEqual(diagnostics.pendingCandidates, 1);
    assert.strictEqual(diagnostics.iceCandidateErrors.length, 1);
    assert.strictEqual(diagnostics.iceCandidateErrors[0].errorCode, 401);
    assert.deepEqual(
      manager.diagnosticsFor(1, 3).iceCandidateErrors,
      [],
      "a peer without a connection has no errors"
    );
  });

  test("reserves an idle mic slot before video and screen audio when no local stream exists", async function (assert) {
    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      canPublishMedia: () => true,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);
    const transceivers = pc.getTransceivers();

    assert.deepEqual(
      transceivers.map((t) => ({
        kind: t.receiver.track.kind,
        direction: t.direction,
      })),
      [
        { kind: "audio", direction: "sendrecv" },
        { kind: "video", direction: "sendrecv" },
        { kind: "audio", direction: "sendrecv" },
        { kind: "video", direction: "sendrecv" },
      ],
      "reserves mic audio first, followed by camera video, screen audio, and screen video"
    );
    assert.strictEqual(
      PeerManager.screenAudioTransceiverFor(pc),
      transceivers[2],
      "keeps screen audio on the second audio transceiver, not the mic slot"
    );
    assert.strictEqual(
      PeerManager.screenVideoTransceiverFor(pc),
      transceivers[3],
      "keeps screen video on the second video transceiver, not the camera slot"
    );
    assert.strictEqual(
      PeerManager.micSenderFor(pc),
      null,
      "reports no active mic sender when no local track is attached"
    );

    const track = { kind: "audio" };
    assert.true(
      await manager.attachMicTrack(1, track),
      "attaches a microphone captured later"
    );
    assert.strictEqual(
      transceivers[0].sender.track,
      track,
      "sends it on the reserved mic slot"
    );
    assert.strictEqual(
      PeerManager.micSenderFor(pc),
      transceivers[0].sender,
      "reports the mic sender once the track is attached"
    );
  });

  test("does not attach a late microphone to a receive-only mic slot", async function (assert) {
    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      canPublishMedia: () => false,
      sendSignal: () => Promise.resolve(),
      flushQueuedSignals: () => Promise.resolve(),
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);

    assert.strictEqual(pc.getTransceivers()[0].direction, "recvonly");
    assert.false(
      await manager.attachMicTrack(1, { kind: "audio" }),
      "reports that the connection must be rebuilt"
    );
    assert.strictEqual(
      pc.getTransceivers()[0].sender.track,
      null,
      "leaves the sender untouched"
    );
  });

  test("an answerer without a microphone turns the offered mic m-line into an idle sender", function (assert) {
    const streams = [];
    const transceiver = (kind, mid, sender = {}) => ({
      mid,
      direction: "recvonly",
      sender: { track: null, setStreams: (s) => streams.push(s), ...sender },
      receiver: { track: { kind } },
    });
    const mic = transceiver("audio", "0");
    const pc = {
      getTransceivers: () => [
        transceiver("audio", null),
        mic,
        transceiver("video", "1"),
        transceiver("audio", "2"),
      ],
    };

    PeerManager.alignMicTransceiverForAnswer(pc);

    assert.strictEqual(mic.direction, "sendrecv", "can send a late mic");
    assert.strictEqual(
      streams.length,
      1,
      "gives the sender a stream so receivers treat it as a microphone"
    );
  });

  test("onicecandidate skips empty end-of-candidates strings and omits null fields", async function (assert) {
    const sentSignals = [];
    let flushCount = 0;

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: async (_roomId, _userId, signal) => {
        sentSignals.push(signal);
      },
      flushQueuedSignals: async () => {
        flushCount++;
      },
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);

    pc.onicecandidate({
      candidate: {
        toJSON: () => ({
          candidate: "candidate:1 1 UDP 2122252543 192.0.2.1 54321 typ host",
          sdpMid: "0",
          sdpMLineIndex: 0,
          usernameFragment: null,
        }),
      },
    });
    pc.onicecandidate({
      candidate: {
        candidate: "",
        sdpMid: null,
        sdpMLineIndex: null,
        usernameFragment: null,
      },
    });

    assert.deepEqual(
      sentSignals,
      [
        {
          type: "candidate",
          candidate: {
            candidate: "candidate:1 1 UDP 2122252543 192.0.2.1 54321 typ host",
            sdpMid: "0",
            sdpMLineIndex: 0,
          },
        },
      ],
      "sends valid candidate fields without null entries and skips empty end-of-candidates"
    );
    assert.strictEqual(
      flushCount,
      1,
      "flushes queued signals on empty-string end-of-candidates"
    );
  });

  test("oniceconnectionstatechange recovery cancels a pending disconnected restart", async function (assert) {
    let restartCount = 0;

    setPeerTimingForTesting({
      restartDisconnectedDelayMs: 40,
      restartImmediateDelayMs: 40,
      maxRestartDelayMs: 200,
      connectionTimeoutMs: 60_000,
      connectingTimeoutMs: 60_000,
    });

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: async () => {
        restartCount++;
      },
      flushQueuedSignals: async () => {},
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const pc = await manager.create(1, 2);

    pc.iceConnectionState = "disconnected";
    pc.oniceconnectionstatechange();
    pc.iceConnectionState = "connected";
    pc.oniceconnectionstatechange();

    await new Promise((resolve) => setTimeout(resolve, 100));

    assert.strictEqual(
      restartCount,
      0,
      "does not restart after ICE recovers to connected"
    );

    pc.iceConnectionState = "disconnected";
    pc.oniceconnectionstatechange();
    pc.iceConnectionState = "completed";
    pc.oniceconnectionstatechange();

    await new Promise((resolve) => setTimeout(resolve, 100));

    assert.strictEqual(
      restartCount,
      0,
      "does not restart after ICE recovers to completed"
    );
  });

  test("restarts peers stuck in connecting past connectingTimeoutMs unless connected in time", async function (assert) {
    const sentSignals = [];

    setPeerTimingForTesting({
      connectionTimeoutMs: 30,
      connectingTimeoutMs: 80,
      restartImmediateDelayMs: 20,
      maxRestartDelayMs: 200,
    });

    const manager = (this.manager = new PeerManager({
      getIceServers: () => [],
      getLocalStream: () => null,
      sendSignal: async (_roomId, _userId, signal) => {
        sentSignals.push(signal);
      },
      flushQueuedSignals: async () => {},
      onTrack: () => {},
      clearSignalQueue: () => {},
      onPeerDestroyed: () => {},
    }));

    const slowConnectedPc = await manager.create(1, 2);
    slowConnectedPc.connectionState = "connecting";
    await new Promise((resolve) => setTimeout(resolve, 45));
    slowConnectedPc.connectionState = "connected";
    slowConnectedPc.onconnectionstatechange();
    await new Promise((resolve) => setTimeout(resolve, 80));

    assert.strictEqual(
      sentSignals.length,
      0,
      "does not restart a connecting peer that connects before connectingTimeoutMs"
    );

    const wedgedPc = await manager.create(1, 3);
    wedgedPc.connectionState = "connecting";
    await new Promise((resolve) => setTimeout(resolve, 150));

    assert.strictEqual(
      sentSignals.length,
      1,
      "restarts a peer that remains stuck in connecting past connectingTimeoutMs"
    );
    assert.strictEqual(sentSignals[0].type, "offer");
  });
});
