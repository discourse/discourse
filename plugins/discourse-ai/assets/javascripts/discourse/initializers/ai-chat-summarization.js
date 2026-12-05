import { apiInitializer } from "discourse/lib/api";
import ChatChannelSummaryButton from "../components/chat-channel-summary-button.gjs";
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

  api.renderInOutlet("chat-channel-navbar-actions", ChatChannelSummaryButton);
  api.renderInOutlet("chat-channel-above-messages", ChatChannelSummaryPanel);
});
