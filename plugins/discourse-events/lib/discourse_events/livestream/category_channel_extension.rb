# frozen_string_literal: true

module DiscourseEvents
  module Livestream
    # A private event's channel carries the event's audience for anything that
    # addresses the channel as a whole, such as the MessageBus publish audience.
    # A channel whose event was removed is addressed to staff only.
    module CategoryChannelExtension
      def read_restricted?
        !livestream_invited_group_names.nil? || super
      end

      # Staff moderate the channel; an invited group only reaches it when it can
      # also reach the channel's category.
      def allowed_group_ids
        return super if livestream_invited_group_names.nil?

        @livestream_allowed_group_ids ||=
          begin
            staff_group_ids = Chat::CategoryChannel::STAFF_GROUP_IDS
            if category.read_restricted?
              staff_group_ids &=
                DiscourseEvents::Livestream::TopicChatChannel.category_group_ids(category)
              if !SiteSetting.suppress_secured_categories_from_admin
                staff_group_ids |= [Group::AUTO_GROUPS[:admins]]
              end
            end
            staff_group_ids |
              DiscourseEvents::Livestream::TopicChatChannel.audience_group_ids(
                livestream_invited_group_names,
                category,
              )
          end
      end

      # MessageBus ORs group ids and user ids, so invitees whose category access
      # comes from a group the event does not invite are addressed by id.
      def allowed_user_ids
        return super if livestream_invited_group_names.nil?

        @livestream_allowed_user_ids ||=
          begin
            invitee_ids =
              DiscourseEvents::Livestream::TopicChatChannel.audience_user_ids(
                livestream_invited_group_names,
                category,
                covered_group_ids: allowed_group_ids,
              )
            staff_ids =
              User
                .real
                .staff
                .where.not(id: GroupUser.where(group_id: allowed_group_ids).select(:user_id))
                .filter_map { |user| user.id if user.guardian.can_join_chat_channel?(self) }
            invitee_ids | staff_ids
          end
      end

      def message_bus_group_ids
        audiences = super
        return audiences if livestream_invited_group_names.nil? || !category.read_restricted?

        audiences |
          DiscourseEvents::Livestream::TopicChatChannel
            .category_group_ids(category)
            .map do |group_id|
              Chat.restricted_category_message_bus_audience_id(group_id, staff: true)
            end
      end

      def message_bus_user_ids
        return super if livestream_invited_group_names.nil?

        allowed_user_ids - User.staff.where(id: allowed_user_ids).pluck(:id)
      end

      def reload(*)
        %i[
          @livestream_invited_group_names
          @livestream_allowed_group_ids
          @livestream_allowed_user_ids
        ].each { |name| remove_instance_variable(name) if instance_variable_defined?(name) }

        super
      end

      private

      # Publishing a message asks for the audience several times, so it is
      # resolved once per channel instance.
      def livestream_invited_group_names
        return @livestream_invited_group_names if defined?(@livestream_invited_group_names)

        @livestream_invited_group_names =
          DiscourseEvents::Livestream::TopicChatChannel.restricted_audience_for(id)
      end
    end
  end
end
