import { module, test } from "qunit";
import MeshSignalHandler from "discourse/plugins/live/discourse/lib/live/mesh-signal-handler";

const ROOM_ID = 1;
const CURRENT_USER_ID = 10;
const REMOTE_USER_ID = 20;

function fakePeerConnection() {
  return {
    signalingState: "stable",
    remoteDescription: null,
    getTransceivers: () => [],
    setRemoteDescription: async () => {},
    createAnswer: async () => ({ type: "answer", sdp: "v=0\r\n" }),
    setLocalDescription: async () => {},
  };
}

function buildHandler(room, { hadPeer = true } = {}) {
  const pc = fakePeerConnection();
  const created = [];
  const destroyed = [];
  const sent = [];
  const pending = [];

  const handler = new MeshSignalHandler({
    peerManager: {
      has: () => hadPeer,
      create: async (_roomId, userId) => {
        created.push(userId);
        return pc;
      },
      destroy: (_roomId, userId) => destroyed.push(userId),
      clearOfferRetry() {},
      clearPeerRestart() {},
      flushPendingCandidates: async () => {},
    },
    signaling: {
      send: async (_roomId, userId, description) =>
        sent.push([userId, description.type]),
    },
    presencePending: { mark: (_roomId, userId) => pending.push(userId) },
    getCurrentUserId: () => CURRENT_USER_ID,
    isActiveRoom: () => true,
    getRoom: () => room,
    isRoleChangeInProgress: () => false,
    onOfferHandled: async () => {},
  });

  return { handler, created, destroyed, sent, pending };
}

function offerFromRemote() {
  return {
    sender_id: REMOTE_USER_ID,
    sender: { id: REMOTE_USER_ID, username: "remote" },
    events: [{ type: "offer", sdp: "v=0\r\n" }],
  };
}

module("Live | Unit | Lib | mesh-signal-handler", function () {
  test("answers a renegotiation offer from a reconnecting stage speaker", async function (assert) {
    const { handler, destroyed, sent } = buildHandler({
      id: ROOM_ID,
      room_type: "stage",
      active_participants: [
        { id: CURRENT_USER_ID, role: "participant" },
        { id: REMOTE_USER_ID, role: "speaker", reconnecting: true },
      ],
    });

    await handler.handle(ROOM_ID, offerFromRemote());

    assert.deepEqual(destroyed, [], "keeps the existing connection");
    assert.deepEqual(sent, [[REMOTE_USER_ID, "answer"]], "answers the offer");
  });

  test("tears down a stage peer whose sender is not on the roster", async function (assert) {
    const { handler, destroyed, sent } = buildHandler({
      id: ROOM_ID,
      room_type: "stage",
      active_participants: [{ id: CURRENT_USER_ID, role: "participant" }],
    });

    await handler.handle(ROOM_ID, offerFromRemote());

    assert.deepEqual(destroyed, [REMOTE_USER_ID]);
    assert.deepEqual(sent, []);
  });

  test("does not start the presence grace window for a reconnecting member's offer", async function (assert) {
    const { handler, destroyed, sent, pending } = buildHandler({
      id: ROOM_ID,
      room_type: "open",
      active_participants: [
        { id: CURRENT_USER_ID },
        { id: REMOTE_USER_ID, reconnecting: true },
      ],
    });

    await handler.handle(ROOM_ID, offerFromRemote());

    assert.deepEqual(
      pending,
      [],
      "the connection is not torn down when the grace window expires"
    );
    assert.deepEqual(destroyed, []);
    assert.deepEqual(sent, [[REMOTE_USER_ID, "answer"]]);
  });

  test("does not open a new stage connection for a reconnecting member", async function (assert) {
    const { handler, created, sent } = buildHandler(
      {
        id: ROOM_ID,
        room_type: "stage",
        active_participants: [
          { id: CURRENT_USER_ID, role: "speaker" },
          { id: REMOTE_USER_ID, role: "participant", reconnecting: true },
        ],
      },
      { hadPeer: false }
    );

    await handler.handle(ROOM_ID, offerFromRemote());

    assert.deepEqual(created, [], "needs confirmed presence for a new peer");
    assert.deepEqual(sent, []);
  });

  test("gives a new connection from a reconnecting member in an open room the presence grace window", async function (assert) {
    const { handler, sent, pending } = buildHandler(
      {
        id: ROOM_ID,
        room_type: "open",
        active_participants: [
          { id: CURRENT_USER_ID },
          { id: REMOTE_USER_ID, reconnecting: true },
        ],
      },
      { hadPeer: false }
    );

    await handler.handle(ROOM_ID, offerFromRemote());

    assert.deepEqual(sent, [[REMOTE_USER_ID, "answer"]]);
    assert.deepEqual(
      pending,
      [REMOTE_USER_ID],
      "torn down unless their presence is confirmed"
    );
  });
});
