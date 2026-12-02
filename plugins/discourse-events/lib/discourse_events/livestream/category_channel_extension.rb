# frozen_string_literal: true

module DiscourseEvents
  module Livestream
    # A private event's channel carries the event's audience for anything that
    # addresses the channel as a whole, such as the MessageBus publish audience.
    module CategoryChannelExtension
      def read_restricted?
        livestream_private_event.present? || super
      end

      # Staff moderate the channel; an invited group only reaches it when it can
      # also reach the channel's category.
      def allowed_group_ids
        event = livestream_private_event
        return super if event.nil?

        Chat::CategoryChannel::STAFF_GROUP_IDS |
          DiscourseEvents::Livestream::TopicChatChannel.audience_group_ids(event, category)
      end

      # MessageBus ORs group ids and user ids, so invitees whose category access
      # comes from a group the event does not invite are addressed by id.
      def allowed_user_ids
        event = livestream_private_event
        return super if event.nil?

        DiscourseEvents::Livestream::TopicChatChannel.audience_user_ids(
          event,
          category,
          covered_group_ids: allowed_group_ids,
        )
      end

      private

      def livestream_private_event
        return @livestream_private_event if defined?(@livestream_private_event)

        @livestream_private_event =
          DiscourseEvents::Livestream::TopicChatChannel.private_event_for(id)
      end
    end
  end
end
