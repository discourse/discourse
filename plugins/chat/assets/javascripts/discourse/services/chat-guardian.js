import Service, { service } from "@ember/service";
import Category from "discourse/models/category";

export default class ChatGuardian extends Service {
  @service currentUser;
  @service siteSettings;

  /**
   * Ids of the categories in which a non-staff user may create channels. The
   * user's own list covers categories that aren't loaded, and the category flag
   * covers ones created since the page loaded.
   */
  get managedCategoryIds() {
    const flaggedIds = Category.list()
      .filter((category) => category.can_create_chat_channel)
      .map((category) => category.id);

    return [
      ...new Set([
        ...(this.currentUser?.managed_chat_category_ids ?? []),
        ...flaggedIds,
      ]),
    ];
  }

  canCreateChannel() {
    return (
      this.currentUser?.staff ||
      (this.canUseChat() && this.managedCategoryIds.length > 0)
    );
  }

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
