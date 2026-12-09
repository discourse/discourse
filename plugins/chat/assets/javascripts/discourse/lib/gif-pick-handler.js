// Builds the customPickHandler passed to GifsModal from the chat composer's
// GIF button. Extracted so the send + draft-reset interplay can be unit tested.
//
// The returned handler:
//   - Sends the picked GIF as a chat message in the active context (channel or
//     thread), forwarding inReplyTo when a reply target is set.
//   - On a successful send, resets the *correct* draft (thread when in a
//     thread context, channel otherwise) for the given user.
//   - On send failure, leaves the draft intact so the user can retry.
export function buildGifPickHandler({ api, draft, isThread, currentUser }) {
  const draftHolder = isThread ? draft.thread : draft.channel;

  return async (message) => {
    try {
      await api.sendChatMessage(draft.channel.id, {
        message,
        threadId: isThread ? draft.thread?.id : null,
        inReplyToId: draft.inReplyTo?.id ?? null,
      });
    } catch {
      return;
    }
    draftHolder?.resetDraft?.(currentUser);
  };
}

export function buildChatPickerSelectHandler({ api, composer, currentUser }) {
  return (value, tab) => {
    if (composer.disabled) {
      return;
    }

    if (tab.id === "emoji") {
      composer.onSelectEmoji(value);
      return;
    }

    if (composer.sendPickedGif) {
      return composer.sendPickedGif(value);
    }

    return buildGifPickHandler({
      api,
      draft: composer.draft,
      isThread: composer.context === "thread",
      currentUser,
    })(value);
  };
}
