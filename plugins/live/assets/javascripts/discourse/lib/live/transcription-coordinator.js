import { tracked } from "@glimmer/tracking";
import { ajax } from "discourse/lib/ajax";
import { manuallyTrack } from "discourse/lib/tracked-tools";
import Composer from "discourse/models/composer";
import Draft from "discourse/models/draft";
import { i18n } from "discourse-i18n";
import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
import {
  isSttModel,
  preferredSttModel,
  setPreferredSttModel,
  sttModelEngine,
  sttModelUrl,
} from "./stt-models.js";
import SubtitlesManager from "./subtitles.js";
import TranscriptDraftSync from "./transcript-draft-sync.js";
import { transcriptToMarkdown } from "./transcript-markdown.js";
import TranscriptRecorder from "./transcript-recorder.js";

// Owns the speech-to-text pipeline and both of its consumers: the caption
// overlay and the transcript recorder (with its composer-draft sync). The
// webrtc service delegates its subtitles/transcript API here and forwards
// stream attach/detach events as rooms and participants come and go.
export default class TranscriptionCoordinator {
  @tracked enabled = false;
  @tracked loading = false;
  @tracked progress = null;
  @tracked captions = [];
  @tracked revision = 0;
  @tracked sttModel = preferredSttModel();

  #subtitles;
  #transcript;
  #transcriptDraft;
  #captionCounter = 0;

  #siteSettings;
  #getParticipantSessionId;
  #getCurrentUserId;
  #getRoom;
  #isActiveRoom;
  #getActiveRoomIds;
  #getRemoteUserIds;
  #getRemoteStream;
  #getLocalStream;
  #setParticipantTranscribing;
  #saveDraft;
  #openComposer;
  #showError;

  constructor({
    siteSettings,
    getParticipantSessionId = () => undefined,
    getCurrentUserId,
    getRoom,
    isActiveRoom,
    getActiveRoomIds,
    getRemoteUserIds,
    getRemoteStream,
    getLocalStream,
    setParticipantTranscribing,
    saveDraft,
    openComposer,
    showError,
    createSubtitles = (options) => new SubtitlesManager(options),
  }) {
    this.#siteSettings = siteSettings;
    this.#getParticipantSessionId = getParticipantSessionId;
    this.#getCurrentUserId = getCurrentUserId;
    this.#getRoom = getRoom;
    this.#isActiveRoom = isActiveRoom;
    this.#getActiveRoomIds = getActiveRoomIds;
    this.#getRemoteUserIds = getRemoteUserIds;
    this.#getRemoteStream = getRemoteStream;
    this.#getLocalStream = getLocalStream;
    this.#setParticipantTranscribing = setParticipantTranscribing;
    this.#saveDraft = saveDraft;
    this.#openComposer = openComposer;
    this.#showError = showError;

    this.#transcript = new TranscriptRecorder({
      onChange: () => {
        this.revision++;
        this.#transcriptDraft?.markDirty();
      },
    });

    this.#transcriptDraft = new TranscriptDraftSync({
      save: (key, sequence, data) => this.#saveDraft(key, sequence, data),
      buildData: () => this.#draftData(),
    });

    this.#subtitles = createSubtitles({
      onCaption: (roomId, userId, utterance) => {
        this.#upsertCaption(roomId, userId, utterance);
        this.#transcript.record(
          roomId,
          userId,
          this.#participantUsername(roomId, userId),
          utterance
        );
      },
      onLoadingChange: () => {
        this.loading = this.#subtitles.loading;
        if (!this.loading) {
          this.progress = null;
        }
      },
      onProgress: ({ loaded, total }) => {
        if (total > 0) {
          this.progress = Math.min(100, Math.round((loaded / total) * 100));
        }
      },
      onError: () => this.#handleError(),
    });

    this.enabled = this.available && this.#subtitles.isPreferred();
    this.#subtitles.setEnabled(this.enabled, {
      modelBaseUrl: this.#modelBaseUrl,
      engine: this.#modelEngine,
    });
  }

  get available() {
    return (
      !!this.#siteSettings.live_subtitles_enabled &&
      SubtitlesManager.isSupported()
    );
  }

  get #modelBaseUrl() {
    return sttModelUrl(
      this.sttModel,
      this.#siteSettings.live_stt_model_base_url
    );
  }

  get #modelEngine() {
    return sttModelEngine(this.sttModel);
  }

  get recording() {
    manuallyTrack(this.revision);
    return this.#transcript.recording;
  }

  get roomId() {
    manuallyTrack(this.revision);
    return this.#transcript.roomId;
  }

  get entries() {
    manuallyTrack(this.revision);
    return this.#transcript.entries;
  }

  get entriesRoomId() {
    manuallyTrack(this.revision);
    return this.#transcript.entriesRoomId;
  }

  get startedAt() {
    manuallyTrack(this.revision);
    return this.#transcript.startedAt;
  }

  destroy() {
    this.#subtitles.destroy();
    this.#transcriptDraft.dispose();
  }

  toggle() {
    this.enabled = !this.enabled;
    this.#subtitles.setPreference(this.enabled);
    this.#syncSttEngine();
  }

  setSttModel(model) {
    if (!isSttModel(model) || model === this.sttModel) {
      return;
    }
    this.sttModel = model;
    setPreferredSttModel(model);
    this.#syncSttEngine();
  }

  isTranscribingRoom(roomId) {
    return this.recording && Number(this.roomId) === Number(roomId);
  }

  toggleRecording(roomId) {
    if (this.recording) {
      this.#stopRecording();
      return;
    }

    if (!this.available || !this.#isActiveRoom(roomId)) {
      return;
    }

    this.#transcript.start(roomId);
    this.#transcriptDraft.start(roomId, this.#transcript.startedAt);
    this.#syncSttEngine();
    this.#broadcastTranscribingState(roomId, true);
  }

  recordReaction(roomId, userId, username, emoji) {
    this.#transcript.recordReaction(roomId, userId, username, emoji);
  }

  // Leaving the recorded room ends the recording; the transcript gathered so
  // far is kept for consumption.
  stopIfTranscribing(roomId) {
    if (this.isTranscribingRoom(roomId)) {
      this.#stopRecording();
    }
  }

  // Hands the transcript over to the composer: recording stops, the last
  // utterances are flushed into the draft, and the draft opens for editing.
  // The server copy wins — the user may have edited it in another session.
  async openDraft() {
    const draftKey = this.#transcriptDraft.key;
    if (!draftKey) {
      return;
    }

    await this.#stopRecording();

    let draft = null;
    let draftSequence = this.#transcriptDraft.sequence;
    try {
      const result = await Draft.get(draftKey);
      draft = result.draft;
      draftSequence = result.draft_sequence ?? draftSequence;
    } catch {
      // fall through to the locally built copy
    }
    draft ||= this.#draftData();
    if (!draft) {
      return;
    }

    this.#openComposer({ draft, draftKey, draftSequence });
  }

  // Mirrors the local pipeline into the transcriber while recording. Safe to
  // call repeatedly: attach is a no-op for an unchanged track and rebuilds
  // the tap when a device switch or suppression change replaced it.
  syncLocalTap() {
    const currentUserId = this.#getCurrentUserId();
    if (!this.recording || !currentUserId) {
      return;
    }

    const roomId = this.roomId;
    const localStream = this.#getLocalStream();
    if (localStream) {
      this.#subtitles.attach(roomId, currentUserId, localStream);
    } else {
      this.#subtitles.detach(roomId, currentUserId);
    }
  }

  attachRemote(roomId, userId, stream) {
    this.#subtitles.attach(roomId, userId, stream);
  }

  detach(roomId, userId) {
    this.#subtitles.detach(roomId, userId);
  }

  detachRoom(roomId) {
    this.#subtitles.detachRoom(roomId);
    // Rejoining should start with a clean overlay, not replay whatever was
    // on screen (or still in the transcription queue) when we left.
    if (this.captions.length) {
      this.captions = this.captions.filter(
        (caption) => Number(caption.roomId) !== Number(roomId)
      );
    }
  }

  captionsFor(roomId) {
    return this.captions.filter(
      (caption) => Number(caption.roomId) === Number(roomId)
    );
  }

  #stopRecording() {
    if (!this.#transcript.recording) {
      return;
    }

    const roomId = this.#transcript.roomId;
    // Entries survive the stop so the finished transcript can be consumed.
    this.#transcript.stop();
    // Flushes the last utterances into the draft; the draft itself stays.
    const flushed = this.#transcriptDraft.stop();
    const currentUserId = this.#getCurrentUserId();
    if (currentUserId) {
      this.#subtitles.detach(roomId, currentUserId);
    }
    this.#syncSttEngine();
    this.#broadcastTranscribingState(roomId, false);
    return flushed;
  }

  // The consent signal: a roster flag every participant's client renders as
  // a quiet badge. Best effort — the transcript itself never leaves this
  // browser. Skipped when the room is already gone (leave teardown), since
  // the roster dies with the membership.
  #broadcastTranscribingState(roomId, transcribing) {
    if (!this.#isActiveRoom(roomId)) {
      return;
    }

    this.#setParticipantTranscribing(roomId, transcribing);
    ajax(`/live/rooms/${roomId}/state`, {
      type: "POST",
      data: {
        transcribing,
        participant_session_id: this.#getParticipantSessionId(roomId),
      },
    }).catch(() => {});
  }

  // The speech-to-text pipeline serves two consumers: the caption overlay
  // (enabled) and the transcript recorder. It runs while either wants it,
  // tapping every remote stream plus — only while recording — the local mic,
  // so the transcript includes the current user.
  #syncSttEngine() {
    const enabled = this.enabled || this.recording;
    this.#subtitles.setEnabled(enabled, {
      modelBaseUrl: this.#modelBaseUrl,
      engine: this.#modelEngine,
    });

    if (!enabled) {
      this.captions = [];
      return;
    }

    for (const roomId of this.#getActiveRoomIds()) {
      for (const userId of this.#getRemoteUserIds(roomId)) {
        this.#subtitles.attach(
          roomId,
          userId,
          this.#getRemoteStream(roomId, userId)
        );
      }
    }
    this.syncLocalTap();
  }

  #draftData() {
    const entries = this.#transcript.entries;
    if (!entries.length) {
      return null;
    }

    const room = this.#getRoom(this.#transcript.entriesRoomId);
    return {
      reply: transcriptToMarkdown(entries, {
        chatMarkup: !!this.#siteSettings.chat_enabled,
        roomName: room?.name,
      }),
      title: i18n("live.transcript.draft_title", {
        room: room?.name ?? "",
      }),
      action: Composer.CREATE_TOPIC,
      archetypeId: "regular",
    };
  }

  // One caption line per utterance: interim passes update the line in place
  // while the speaker is still talking, the final pass replaces it, and a
  // null text withdraws it (VAD misfire, or a final that heard nothing).
  #upsertCaption(roomId, userId, { id: utteranceId, text, final }) {
    const existingIndex = this.captions.findIndex(
      (caption) =>
        caption.utteranceId === utteranceId &&
        Number(caption.userId) === Number(userId) &&
        Number(caption.roomId) === Number(roomId)
    );

    if (!text) {
      if (existingIndex !== -1) {
        this.captions = this.captions.filter(
          (_, index) => index !== existingIndex
        );
      }
      return;
    }

    if (existingIndex !== -1) {
      this.captions = this.captions.map((caption, index) =>
        index === existingIndex
          ? { ...caption, text, interim: !final, at: Date.now() }
          : caption
      );
      return;
    }

    // Captions carry a display-name snapshot so a line outlives its speaker
    // leaving the roster.
    this.captions = [
      ...this.captions.slice(-19),
      {
        id: ++this.#captionCounter,
        utteranceId,
        roomId,
        userId,
        username: this.#participantUsername(roomId, userId),
        text,
        interim: !final,
        at: Date.now(),
      },
    ];
  }

  #participantUsername(roomId, userId) {
    return (this.#getRoom(roomId)?.active_participants || []).find(
      (p) => Number(p?.id) === Number(userId)
    )?.username;
  }

  // Model or runtime failures turn the toggles back off (mirroring the noise
  // suppression contract) so the UI never shows an enabled-but-dead state.
  #handleError() {
    liveLog.warn("[live] subtitles failed");

    const captionsWereEnabled = this.enabled;
    const wasRecording = this.recording;

    if (!captionsWereEnabled && !wasRecording) {
      return;
    }

    if (captionsWereEnabled) {
      this.enabled = false;
      this.#subtitles.setPreference(false);
    }

    if (wasRecording) {
      this.#stopRecording();
    } else {
      this.#subtitles.setEnabled(false);
      this.captions = [];
    }

    let errorKey;
    if (captionsWereEnabled && wasRecording) {
      errorKey = "live.caption_settings.failed_with_transcript";
    } else if (captionsWereEnabled) {
      errorKey = "live.caption_settings.failed";
    } else {
      errorKey = "live.transcript.failed";
    }
    this.#showError(errorKey);
  }
}
