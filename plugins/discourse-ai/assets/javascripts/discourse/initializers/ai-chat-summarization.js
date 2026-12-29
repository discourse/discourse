import { apiInitializer } from "discourse/lib/api";
import ChatChannelSummaryPanel from "../components/chat-channel-summary-panel.gjs";

export default apiInitializer((api) => {
  const siteSettings = api.container.lookup("service:site-settings");
  const currentUser = api.getCurrentUser();
  const chatService = api.container.lookup("service:chat");

  if (
    !siteSettings.chat_enabled ||
    !chatService?.userCanChat ||
    !currentUser?.can_summarize_chat
  ) {
    return;
  }

  const chatChannelSummary = api.container.lookup(
    "service:chat-channel-summary"
  );

  api.registerChatChannelNavbarAction({
    id: "ai-summary",
    icon: "discourse-sparkles",
    label: "discourse_ai.summarization.chat.title",
    displayed: (channel) =>
      Boolean(channel?.messageListMeta?.can_summarize_chat),
    active: (channel) => chatChannelSummary.isOpenFor(channel.id),
    action: (channel) => chatChannelSummary.toggle(channel.id),
  });
  api.renderInOutlet("chat-channel-above-messages", ChatChannelSummaryPanel);
});
