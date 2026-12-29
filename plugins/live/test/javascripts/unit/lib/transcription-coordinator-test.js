import { settled } from "@ember/test-helpers";
import { setupTest } from "ember-qunit";
import { module, test } from "qunit";
import sinon from "sinon";
import pretender, { response } from "discourse/tests/helpers/create-pretender";
import SubtitlesManager from "discourse/plugins/live/discourse/lib/live/subtitles";
import TranscriptionCoordinator from "discourse/plugins/live/discourse/lib/live/transcription-coordinator";

module("Live | Unit | Lib | transcription-coordinator", function (hooks) {
  setupTest(hooks);

  hooks.beforeEach(function () {
    sinon.stub(SubtitlesManager, "isSupported").returns(true);

    this.stateRequests = [];
    pretender.post("/live/rooms/1/state", (request) => {
      this.stateRequests.push(request.requestBody);
      return response({});
    });

    this.enabledCalls = [];
    this.preferenceCalls = [];
    this.detached = [];
    this.savedDrafts = [];
    this.transcribingStates = [];
    this.errors = [];
    this.subtitlesCallbacks = null;

    const fakeSubtitles = {
      loading: false,
      isPreferred: () => false,
      setEnabled: (enabled) => {
        this.enabledCalls.push(enabled);
      },
      setPreference: (enabled) => {
        this.preferenceCalls.push(enabled);
      },
      attach: () => {},
      detach: (roomId, userId) => {
        this.detached.push({ roomId, userId });
      },
      detachRoom: () => {},
      destroy: () => {},
    };

    this.coordinator = new TranscriptionCoordinator({
      siteSettings: {
        live_subtitles_enabled: true,
        chat_enabled: true,
      },
      getParticipantSessionId: () => "session-1",
      getCurrentUserId: () => 1,
      getRoom: () => ({
        id: 1,
        name: "Weekly Sync",
        active_participants: [{ id: 1, username: "alice" }],
      }),
      isActiveRoom: (roomId) => roomId === 1,
      getActiveRoomIds: () => [1],
      getRemoteUserIds: () => [],
      getRemoteStream: () => null,
      getLocalStream: () => ({ id: "local-stream" }),
      setParticipantTranscribing: (roomId, transcribing) => {
        this.transcribingStates.push({ roomId, transcribing });
      },
      saveDraft: async (key, sequence, data) => {
        this.savedDrafts.push({ key, sequence, data });
        return { draft_sequence: sequence + 1 };
      },
      openComposer: () => {},
      showError: (key) => {
        this.errors.push(key);
      },
      createSubtitles: (options) => {
        this.subtitlesCallbacks = options;
        return fakeSubtitles;
      },
    });
  });

  hooks.afterEach(function () {
    this.coordinator.destroy();
  });

  test("error while only recording a transcript stops recording cleanly and reports transcript failure", async function (assert) {
    this.coordinator.toggleRecording(1);
    this.subtitlesCallbacks.onCaption(1, 1, {
      id: "utt-1",
      text: "Hello everyone",
      final: true,
    });

    this.subtitlesCallbacks.onError();
    await settled();

    assert.false(this.coordinator.recording, "stops transcript recording");
    assert.strictEqual(
      this.savedDrafts.length,
      1,
      "flushes the pending transcript draft"
    );
    assert.deepEqual(
      this.transcribingStates.at(-1),
      { roomId: 1, transcribing: false },
      "clears the local transcribing roster state"
    );
    assert.strictEqual(
      new URLSearchParams(this.stateRequests.at(-1)).get("transcribing"),
      "false",
      "broadcasts transcribing=false to the room"
    );
    assert.deepEqual(
      this.detached,
      [{ roomId: 1, userId: 1 }],
      "detaches the local mic tap"
    );
    assert.false(
      this.enabledCalls.at(-1),
      "disables the speech-to-text engine"
    );
    assert.deepEqual(
      this.preferenceCalls,
      [],
      "does not touch the caption preference when captions were off"
    );
    assert.deepEqual(
      this.errors,
      ["live.transcript.failed"],
      "reports transcript failure instead of blaming captions"
    );
  });

  test("error while only captions are enabled turns off captions and reports caption failure", async function (assert) {
    this.coordinator.toggle();
    this.subtitlesCallbacks.onCaption(1, 1, {
      id: "utt-1",
      text: "Hello everyone",
      final: true,
    });

    this.subtitlesCallbacks.onError();
    await settled();

    assert.false(this.coordinator.enabled, "turns off captions");
    assert.deepEqual(this.coordinator.captions, [], "clears captions");
    assert.false(this.preferenceCalls.at(-1), "clears the caption preference");
    assert.false(
      this.enabledCalls.at(-1),
      "disables the speech-to-text engine"
    );
    assert.deepEqual(
      this.errors,
      ["live.caption_settings.failed"],
      "reports caption failure when only captions were enabled"
    );
  });

  test("error while captions and transcript recording are both active turns off captions, stops recording cleanly, and reports both failed", async function (assert) {
    this.coordinator.toggle();
    this.coordinator.toggleRecording(1);
    this.subtitlesCallbacks.onCaption(1, 1, {
      id: "utt-1",
      text: "Hello everyone",
      final: true,
    });

    this.subtitlesCallbacks.onError();
    await settled();

    assert.false(this.coordinator.enabled, "turns off captions");
    assert.false(this.coordinator.recording, "stops transcript recording");
    assert.deepEqual(this.coordinator.captions, [], "clears captions");
    assert.false(this.preferenceCalls.at(-1), "clears the caption preference");
    assert.strictEqual(
      this.savedDrafts.length,
      1,
      "flushes the pending transcript draft"
    );
    assert.deepEqual(
      this.transcribingStates.at(-1),
      { roomId: 1, transcribing: false },
      "clears the local transcribing roster state"
    );
    assert.strictEqual(
      new URLSearchParams(this.stateRequests.at(-1)).get("transcribing"),
      "false",
      "broadcasts transcribing=false to the room"
    );
    assert.deepEqual(
      this.detached,
      [{ roomId: 1, userId: 1 }],
      "detaches the local mic tap"
    );
    assert.false(
      this.enabledCalls.at(-1),
      "disables the speech-to-text engine"
    );
    assert.deepEqual(
      this.errors,
      ["live.caption_settings.failed_with_transcript"],
      "reports both captions and transcript failure when both were active"
    );
  });
});
