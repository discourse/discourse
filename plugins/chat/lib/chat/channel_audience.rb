# frozen_string_literal: true

module Chat
  module ChannelAudience
    def self.for_user(guardian)
      return [] unless guardian && SiteSetting.enable_category_moderation_acl

      guardian
        .chat_channel_access
        .joinable_channels
        .where(type: Chat::CategoryChannel.sti_name)
        .pluck(:id)
        .map { |channel_id| MessageBus::ResourceAudience.group("chat", channel_id) }
    end

    def self.for_review_flag(channel)
      moderated_address(channel) || { group_ids: [Group::AUTO_GROUPS[:staff]] }
    end

    def self.for_hidden_thread(channel)
      address = moderated_address(channel)
      return address if address

      candidates = User.staff
      if channel.direct_message_channel?
        candidates = candidates.where(id: channel.allowed_user_ids)
      elsif channel.category_channel? && SiteSetting.enable_category_group_moderation
        members = GroupUser.where(group_id: channel.chatable.moderating_group_ids)
        candidates = candidates.or(User.where(id: members.select(:user_id)))
      end

      ids =
        candidates.real.filter_map do |user|
          user.id if user.guardian.can_join_chat_channel?(channel)
        end
      { user_ids: ids } if ids.present?
    end

    def self.moderated_address(channel)
      return unless channel.category_channel? && SiteSetting.enable_category_moderation_acl

      MessageBus::ResourceAudience.address(
        "chat-moderation",
        channel.id,
        also: [MessageBus::ResourceAudience.group("chat", channel.id)],
      )
    end
    private_class_method :moderated_address

    def self.presence_config(channel)
      if (group = protected_channel_group(channel))
        return PresenceChannel::Config.new(resource_group: group)
      end

      PresenceChannel::Config.new.tap do |config|
        config.allowed_user_ids = channel.allowed_user_ids

        if channel.category_channel? && channel.read_restricted?
          config.allowed_group_ids = channel.allowed_group_ids
          config.publish_group_ids =
            channel.allowed_group_ids.map do |group_id|
              Chat.restricted_category_message_bus_audience_id(group_id)
            end
          config.required_group_ids = Chat.message_bus_allowed_group_ids
        elsif channel.category_channel? && Chat.anonymous_public_channel_access_allowed?
          config.public = true
        elsif channel.category_channel?
          config.allowed_group_ids = Chat.message_bus_allowed_group_ids
        end
      end
    end

    def self.protected_channel_group(channel)
      return unless channel.category_channel? && SiteSetting.enable_category_moderation_acl
      return if !channel.read_restricted? && Chat.anonymous_public_channel_access_allowed?

      MessageBus::ResourceAudience.group("chat", channel.id)
    end

    private_class_method :protected_channel_group

    def self.for_channel(channel)
      group = protected_channel_group(channel)
      return { group_ids: [group] } if group

      if channel.category_channel? && channel.read_restricted?
        group_ids =
          channel.allowed_group_ids.map do |group_id|
            Chat.restricted_category_message_bus_audience_id(group_id)
          end
        return { group_ids:, user_ids: channel.allowed_user_ids.presence }.compact
      end

      group_ids = channel.allowed_group_ids.presence
      if group_ids.blank? && channel.category_channel? && !channel.read_restricted?
        return {} if Chat.anonymous_public_channel_access_allowed?

        group_ids = Chat.message_bus_allowed_group_ids
      end

      { user_ids: channel.allowed_user_ids.presence, group_ids: group_ids }.compact
    end

    def self.allows?(guardian, channel_id, stream, data, moderators: false)
      return false unless SiteSetting.chat_enabled
      channel = Chat::Channel.find_by(id: channel_id)
      return false unless channel && guardian.can_join_chat_channel?(channel)

      if (thread_id = stream[%r{/thread/(\d+)\z}, 1])
        thread = Chat::Thread.includes(:original_message).find_by(channel_id:, id: thread_id)
        return false unless thread && guardian.can_see_chat_thread?(thread)
      end

      return true unless moderators
      return false unless guardian.chat_channel_access.moderate?(channel)
      data = data.with_indifferent_access
      return true unless data[:type].to_s == "flag"

      Reviewable.viewable_by(guardian.user, guardian:, preload: false).exists?(
        id: data[:reviewable_id],
      )
    end
  end
end
