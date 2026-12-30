import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";

module("Live | Unit | Service | live-rooms", function (hooks) {
  setupTest(hooks);

  test("room edits preserve user-specific state across shared updates", function (assert) {
    const service = this.owner.lookup("service:live-rooms");
    const membership = { id: 1, role_name: "moderator" };
    service.upsertRoom({
      id: 1,
      slug: "watercooler",
      name: "watercooler",
      can_manage: true,
      can_invite: true,
      membership,
      livekit_enabled: true,
    });

    service.handleDirectoryEvent({
      type: "updated",
      room: { id: 1, slug: "watercooler", name: "Watercooler" },
    });

    const room = service.roomById(1);
    assert.strictEqual(room.name, "Watercooler", "the edited name is applied");
    assert.true(room.can_manage, "the room can still be edited");
    assert.true(room.can_invite, "invitation permissions are preserved");
    assert.deepEqual(room.membership, membership, "membership is preserved");
    assert.true(room.livekit_enabled, "manager-only settings are preserved");
  });

  test("disconnecting call chat clears the DM integration immediately", function (assert) {
    const service = this.owner.lookup("service:live-rooms");
    service.upsertRoom({
      id: 1,
      slug: "private-call",
      ephemeral: true,
      chat_available: true,
      chat_channel_id: 42,
    });

    service.handleRoomBroadcast({ room_id: 1, type: "chat_disabled" });

    const room = service.roomById(1);
    assert.false(room.chat_available, "the chat panel and toggle are disabled");
    assert.strictEqual(room.chat_channel_id, null, "the DM link is removed");
  });

  test("user-scoped responses can revoke room permissions", function (assert) {
    const service = this.owner.lookup("service:live-rooms");
    service.upsertRoom({
      id: 1,
      slug: "watercooler",
      can_manage: true,
      can_invite: true,
      membership: { id: 1, role_name: "moderator" },
    });

    service.upsertRoom({
      id: 1,
      slug: "watercooler",
      can_manage: false,
      can_invite: false,
      membership: null,
    });

    const room = service.roomById(1);
    assert.false(room.can_manage, "management permissions can be revoked");
    assert.false(room.can_invite, "invitation permissions can be revoked");
    assert.strictEqual(room.membership, null, "membership can be removed");
  });

  test("participant lists keep one canonical order across updates", function (assert) {
    const service = this.owner.lookup("service:live-rooms");

    service.handleDirectoryEvent({
      type: "created",
      room: {
        id: 1,
        slug: "watercooler",
        active_participants: [
          { id: 3, username: "zoe" },
          { id: 1, username: "adam" },
        ],
      },
    });

    assert.deepEqual(
      service.roomById(1).active_participants.map((entry) => entry.username),
      ["adam", "zoe"],
      "directory payloads are normalized"
    );

    service.handleRoomBroadcast({
      room_id: 1,
      type: "participants",
      participants: [
        { id: 2, username: "Mia" },
        { id: 3, username: "zoe" },
        { id: 1, username: "adam" },
      ],
    });

    assert.deepEqual(
      service.roomById(1).active_participants.map((entry) => entry.username),
      ["adam", "Mia", "zoe"],
      "broadcasts arriving in arbitrary order are normalized"
    );

    service.addParticipant(1, { id: 4, username: "bea" });

    assert.deepEqual(
      service.roomById(1).active_participants.map((entry) => entry.username),
      ["adam", "bea", "Mia", "zoe"],
      "locally added participants slot into the canonical order"
    );
  });

  test("signals reach room handlers until the last handler leaves", function (assert) {
    const service = this.owner.lookup("service:live-rooms");
    const messageBus = this.owner.lookup("service:message-bus");
    const subscribe = sinon.spy(messageBus, "subscribe");
    const unsubscribe = sinon.spy(messageBus, "unsubscribe");

    const received = [];
    const handler = (payload) => received.push(payload);
    service.registerRoomHandler(1, handler);
    service.subscribeToSignals(1, 7);
    service.subscribeToSignals(1, 9);

    const signalSubscriptions = subscribe
      .getCalls()
      .filter((call) => call.args[0] === "/live/rooms/1/signal");
    assert.strictEqual(signalSubscriptions.length, 1, "subscribes once");
    assert.strictEqual(
      signalSubscriptions[0].args[2],
      7,
      "replays from the join position"
    );

    signalSubscriptions[0].args[1]({ type: "signal", room_id: 1 });
    assert.deepEqual(received, [{ type: "signal", room_id: 1 }]);

    service.unregisterRoomHandler(1, handler);
    assert.true(
      unsubscribe.calledWith("/live/rooms/1/signal"),
      "stops listening once no handler remains"
    );
  });

  test("keeps a reconnecting member in the roster so they stay visible", function (assert) {
    const service = this.owner.lookup("service:live-rooms");

    service.upsertRoom({
      id: 1,
      slug: "watercooler",
      active_participants: [{ id: 1, username: "adam" }],
    });

    service.handleRoomBroadcast({
      room_id: 1,
      type: "participants",
      participants: [
        { id: 1, username: "adam" },
        { id: 2, username: "mia", reconnecting: true },
      ],
      resuming_ids: [2],
    });

    const entries = service.roomById(1).active_participants;
    assert.deepEqual(
      entries.map((entry) => entry.username),
      ["adam", "mia"],
      "the lapsed member is still listed"
    );
    assert.true(
      entries.find((entry) => entry.id === 2).reconnecting,
      "and is marked as reconnecting"
    );
  });
});
