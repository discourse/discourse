// Each remote user gets one registry-owned MediaStream that incoming mic
// audio and camera video tracks are merged into, plus dedicated per-user
// streams for screen-share video and screen-share audio. Mic audio arrives
// with the sender's stream attached, while the pre-negotiated video and
// screen-audio transceivers deliver bare tracks (no stream), so keying the
// registry on incoming stream identity would make those tracks clobber the
// user's audio entry — and a bare audio track is how screen audio is told
// apart from mic audio. Keeping screen video in its own stream lets a user's
// camera and screen share play simultaneously on separate tiles; keeping
// screen audio in its own stream with its own sink keeps it out of the
// speaking detector and lets one media element never juggle two audio tracks.
export default class RemoteStreamRegistry {
  #streams = new Map();
  #streamToParticipant = new WeakMap();
  #trackOwners = new WeakMap();

  #onChange;
  #onMicTrack;

  constructor({ onChange, onMicTrack }) {
    this.#onChange = onChange;
    this.#onMicTrack = onMicTrack;
  }

  allStreams() {
    return Array.from(this.#streams.values())
      .filter(Array.isArray)
      .flat()
      .map((entry) => entry.stream);
  }

  allScreenAudioStreams() {
    return Array.from(this.#streams.values())
      .filter(Array.isArray)
      .flat()
      .map((entry) => entry.screenAudioStream)
      .filter(Boolean);
  }

  streamsFor(roomId) {
    return (this.#streams.get(roomId) || []).map((entry) => entry.stream);
  }

  screenAudioStreamsFor(roomId) {
    return (this.#streams.get(roomId) || [])
      .map((entry) => entry.screenAudioStream)
      .filter(Boolean);
  }

  streamFor(roomId, userId) {
    return (this.#streams.get(roomId) || []).find(
      (entry) => Number(entry?.userId) === Number(userId)
    )?.stream;
  }

  screenStreamFor(roomId, userId) {
    return (
      (this.#streams.get(roomId) || []).find(
        (entry) => Number(entry?.userId) === Number(userId)
      )?.screenStream ?? null
    );
  }

  userIdsFor(roomId) {
    return (this.#streams.get(roomId) || []).map((entry) =>
      Number(entry?.userId)
    );
  }

  participantFor(stream) {
    return this.#streamToParticipant.get(stream);
  }

  register(
    roomId,
    userId,
    track,
    streams,
    receiver = null,
    { owner = null, mediaKind = null } = {}
  ) {
    if (!roomId || !userId || !track) {
      return;
    }

    const roomStreams = this.#streams.get(roomId) || [];
    const existingIndex = roomStreams.findIndex(
      (entry) => Number(entry?.userId) === Number(userId)
    );

    let entry;
    const next = [...roomStreams];
    if (existingIndex >= 0) {
      entry = next[existingIndex];
    } else {
      entry = { userId, stream: new MediaStream() };
      next.push(entry);
    }

    const isScreenAudio = track.kind === "audio" && !streams?.length;
    const isScreenVideo =
      track.kind === "video" && (mediaKind === "screen" || owner === "obs");

    if (owner) {
      this.#trackOwners.set(track, owner);
    } else {
      this.#trackOwners.delete(track);
    }

    if (isScreenAudio) {
      if (!entry.screenAudioStream) {
        entry.screenAudioStream = new MediaStream();
      }
      const existingTracks = entry.screenAudioStream.getTracks();
      if (!existingTracks.includes(track)) {
        existingTracks.forEach((existing) => {
          this.#trackOwners.delete(existing);
          entry.screenAudioStream.removeTrack(existing);
        });
        entry.screenAudioStream.addTrack(track);
      }
      this.#streamToParticipant.set(entry.screenAudioStream, {
        roomId,
        userId,
        screenAudio: true,
      });
    } else if (isScreenVideo) {
      if (!entry.screenStream) {
        entry.screenStream = new MediaStream();
      }
      const existingTracks = entry.screenStream.getTracks();
      if (!existingTracks.includes(track)) {
        existingTracks.forEach((existing) => {
          this.#trackOwners.delete(existing);
          entry.screenStream.removeTrack(existing);
        });
        entry.screenStream.addTrack(track);
      }
      this.#streamToParticipant.set(entry.screenStream, {
        roomId,
        userId,
        screenVideo: true,
      });
    } else {
      const existingTracks = entry.stream.getTracks();
      if (!existingTracks.includes(track)) {
        existingTracks
          .filter((existing) => existing.kind === track.kind)
          .forEach((existing) => {
            this.#trackOwners.delete(existing);
            entry.stream.removeTrack(existing);
          });
        entry.stream.addTrack(track);
      }
    }

    this.#streams.set(roomId, next);
    this.#streamToParticipant.set(entry.stream, { roomId, userId });
    this.#onChange();

    if (track.kind === "audio" && !isScreenAudio) {
      this.#onMicTrack(roomId, userId, entry.stream, receiver);
    }
  }

  // Revokes a sender's camera video, screen video, and/or screen audio while
  // leaving their microphone playing — what a lost publish entitlement or
  // unsubscribed non-mic LiveKit track costs them. `keepVideo` is shorthand
  // for keeping both video streams (revoking screen audio alone).
  removeMedia(
    roomId,
    userId,
    {
      keepVideo = false,
      keepCamera = keepVideo,
      keepScreenVideo = keepVideo,
      keepScreenAudio = false,
      owner = null,
    } = {}
  ) {
    const entry = (this.#streams.get(roomId) || []).find(
      (candidate) => Number(candidate?.userId) === Number(userId)
    );

    if (!entry) {
      return false;
    }

    const matchesOwner = (track) =>
      !owner || this.#trackOwners.get(track) === owner;
    const cameraTracks = keepCamera
      ? []
      : entry.stream.getVideoTracks().filter(matchesOwner);
    const screenVideoTracks = keepScreenVideo
      ? []
      : (entry.screenStream?.getTracks() || []).filter(matchesOwner);
    const screenAudioTracks = keepScreenAudio
      ? []
      : (entry.screenAudioStream?.getTracks() || []).filter(matchesOwner);

    if (
      !cameraTracks.length &&
      !screenVideoTracks.length &&
      !screenAudioTracks.length
    ) {
      return false;
    }

    cameraTracks.forEach((track) => {
      this.#trackOwners.delete(track);
      entry.stream.removeTrack(track);
    });
    screenVideoTracks.forEach((track) => {
      this.#trackOwners.delete(track);
      entry.screenStream.removeTrack(track);
    });
    if (entry.screenStream && !entry.screenStream.getTracks().length) {
      entry.screenStream = null;
    }
    screenAudioTracks.forEach((track) => {
      this.#trackOwners.delete(track);
      entry.screenAudioStream.removeTrack(track);
    });
    if (
      entry.screenAudioStream &&
      !entry.screenAudioStream.getTracks().length
    ) {
      entry.screenAudioStream = null;
    }

    this.#onChange();
    return true;
  }

  remove(roomId, userId) {
    if (!roomId || !userId) {
      return false;
    }

    const roomStreams = this.#streams.get(roomId);
    if (!roomStreams?.length) {
      return false;
    }

    const filtered = roomStreams.filter(
      (entry) => Number(entry?.userId) !== Number(userId)
    );

    if (filtered.length === roomStreams.length) {
      return false;
    }

    if (filtered.length) {
      this.#streams.set(roomId, filtered);
    } else {
      this.#streams.delete(roomId);
    }

    this.#onChange();
    return true;
  }

  clearRoom(roomId) {
    const entries = this.#streams.get(roomId);
    if (!entries?.length) {
      if (this.#streams.delete(roomId)) {
        this.#onChange();
      }
      return [];
    }

    this.#streams.delete(roomId);
    this.#onChange();
    return entries.map((entry) => Number(entry.userId));
  }
}
