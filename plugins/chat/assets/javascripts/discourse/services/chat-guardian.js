import Service, { service } from "@ember/service";

export default class ChatGuardian extends Service {
  @service currentUser;
  @service siteSettings;

  canEditChatChannel() {
    return this.canUseChat() && this.currentUser.staff;
  }

  // Scoped managers may edit ordinary metadata and delete; everything else
  // stays behind canEditChatChannel.
  canManageCategoryChannel(channel) {
    return (
      this.canUseChat() &&
      !!channel?.isCategoryChannel &&
      (this.currentUser.staff || channel.canManageCategoryChannel)
    );
  }

  canArchiveChannel(channel) {
    return (
      this.canEditChatChannel() &&
      this.siteSettings.chat_allow_archiving_channels &&
      !channel.isArchived &&
      !channel.isReadOnly
    );
  }

  canUseChat() {
    return this.currentUser?.has_chat_enabled && this.siteSettings.chat_enabled;
  }

  canUseGroupChat() {
    return (
      this.currentUser?.staff ||
      this.siteSettings.chat_max_direct_message_users > 1
    );
  }
}
