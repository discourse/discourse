# frozen_string_literal: true

module Chat
  class ChannelAccess
    def initialize(guardian)
      @guardian = guardian
    end

    def create?(location = nil)
      @guardian.is_staff? || @guardian.can_manage_category_private_space?(location)
    end

    def create_in?(location)
      @guardian.can_manage_category_private_space?(location) ||
        (@guardian.is_staff? && @guardian.can_post_in_category?(location))
    end

    def creation_location_ids
      if @guardian.is_staff? || !SiteSetting.chat_enabled || !SiteSetting.enable_public_channels ||
           !@guardian.can_chat?
        return []
      end

      @guardian.category_permissions.managed_ids.to_a
    end

    def manage?(channel)
      channel&.category_channel? && @guardian.can_manage_category_private_space?(channel.chatable)
    end

    def preview?(channel)
      channel&.chatable.present? && @guardian.can_see_chatable?(channel.chatable)
    end

    def moderate?(channel)
      @guardian.is_staff? ||
        (channel.category_channel? && @guardian.is_category_group_moderator?(channel.chatable))
    end

    def join?(channel, ordinary: false, joinable_channel_ids: nil)
      return false unless @guardian.can_chat? && @guardian.can_preview_chat_channel?(channel)
      if joinable_channel_ids && !@guardian.is_anonymous?
        return joinable_channel_ids.include?(channel.id)
      end
      participate?(channel, ordinary:)
    end

    def participate?(channel, ordinary: false)
      return true if channel.direct_message_channel?
      return false unless channel.category_channel?

      actor = posting_guardian
      !!actor&.category_permissions&.replyable?(channel.chatable, ordinary:)
    end

    def joinable_channels(anonymous_preview: false)
      unless @guardian.can_chat?
        if anonymous_preview && Chat.anonymous_public_channel_access_allowed?
          return ChannelAccess.new(Guardian.new).previewable_channels
        end
        return Chat::Channel.none
      end

      actor = posting_guardian
      return Chat::Channel.none unless actor

      categories =
        Category.secured(@guardian).merge(actor.category_permissions.replyable_categories)
      channels = channels_for_categories(categories)
      with_direct_messages(channels)
    end

    def previewable_channels
      with_direct_messages(channels_for_categories(Category.secured(@guardian)))
    end

    private

    def posting_guardian
      return @guardian unless @guardian.is_anonymous?
      return unless SiteSetting.allow_chat_in_anonymous_mode && @guardian.user

      AnonymousShadowCreator.get_master(@guardian.user)&.guardian
    end

    def with_direct_messages(channels)
      return channels unless @guardian.user

      memberships =
        Chat::DirectMessageUser.where(user_id: @guardian.user.id).select(:direct_message_channel_id)
      channels.or(Chat::Channel.where(chatable_type: "DirectMessage", chatable_id: memberships))
    end

    def channels_for_categories(categories)
      visible_categories =
        DiscoursePluginRegistry.apply_modifier(
          :chat_channel_fetcher_category_channels_query,
          categories.where("categories.id = chat_channels.chatable_id"),
          @guardian,
        )
      Chat::Channel.where(chatable_type: "Category").where(visible_categories.arel.exists)
    end
  end
end
