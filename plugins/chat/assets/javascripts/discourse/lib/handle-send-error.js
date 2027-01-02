import ChatMessage from "discourse/plugins/chat/discourse/models/chat-message";

export default function handleSendError(target, message, error, dialog) {
  const reason = error.jqXHR?.responseJSON?.errors?.[0];
  if (
    error.jqXHR?.status === 422 &&
    reason &&
    !target.draft.editing &&
    !target.draft.toJSONDraft()
  ) {
    target.messagesManager.removeMessage(message);
    target.draft = ChatMessage.createDraftMessage(message.channel, {
      user: message.user,
      message: message.message,
      uploads: message.uploads,
      inReplyTo: message.inReplyTo,
      thread: message.thread,
      broadcasted: message.broadcasted,
    });
    dialog.alert(reason);
    return;
  }

  message.setSendError(error);
}
