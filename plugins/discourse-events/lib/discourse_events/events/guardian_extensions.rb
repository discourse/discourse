# frozen_string_literal: true

module DiscourseEvents
  module Events
    module GuardianExtensions
      def can_act_on_invitee?(invitee)
        return false if anonymous?
        user.id == invitee.user_id || can_act_on_discourse_post_event?(invitee.event)
      end

      def can_create_discourse_post_event?
        return false if anonymous?
        @can_create_discourse_post_event ||=
          user.in_any_groups?(SiteSetting.discourse_post_event_allowed_on_groups_map)
      end

      def can_act_on_discourse_post_event?(event)
        return false if anonymous?
        can_create_discourse_post_event? && can_edit_post?(event.post)
      end

      def can_override_discourse_post_event_recurring_topic_mode?
        return false if anonymous?

        user.in_any_groups?(
          SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups_map,
        )
      end

      def can_see_livestream_event?(event)
        event&.livestream? && event.deleted_at.nil? && can_see?(event.post)
      end

      def can_preview_anonymous_public_chat_channel?(channel)
        return false if !super
        return true if authenticated?

        livestream_topic_chat =
          DiscourseEvents::Livestream::TopicChatChannel.find_by(chat_channel_id: channel.id)
        !livestream_topic_chat ||
          can_see_livestream_event?(livestream_topic_chat.topic&.first_post&.event)
      end

      # A private event's channel belongs to the event's audience, not to its
      # category, and a channel whose event was removed is left to staff.
      # `can_join_chat_channel?`, `can_see_chat_message?` and
      # `can_preview_anonymous_public_chat_channel?` all go through here.
      def can_preview_chat_channel?(channel)
        return false if !super
        return true if !channel&.category_channel?

        !inaccessible_livestream_chat_channel_ids.include?(channel.id)
      end

      def can_display_invitee_details?(event)
        return true if !event.private? || can_act_on_discourse_post_event?(event)

        raw_invitees = Array(event.raw_invitees).uniq

        return true if user && event.user_in_invited_group?(user)
        return false if raw_invitees.blank?

        Group
          .visible_groups(user)
          .members_visible_groups(user)
          .where(name: raw_invitees)
          .distinct
          .count == raw_invitees.length
      end

      def can_export_entity?(entity, entity_id = nil, args = nil)
        if entity == "post_event"
          return false if !SiteSetting.discourse_post_event_enabled

          event_id = args&.[](:id) || args&.[]("id")
          event = DiscourseEvents::Events::Event.find_by(id: event_id)

          return event.present? && can_act_on_discourse_post_event?(event)
        end

        super
      end

      def can_reset_discourse_post_event_recurring_topic_mode_on_successor?
        return false if anonymous?
        return false if !can_override_discourse_post_event_recurring_topic_mode?

        user.in_any_groups?(
          SiteSetting.discourse_post_event_recurring_topic_mode_override_allowed_groups_map,
        )
      end

      private

      def inaccessible_livestream_chat_channel_ids
        @inaccessible_livestream_chat_channel_ids ||=
          DiscourseEvents::Livestream::TopicChatChannel
            .inaccessible_to(user)
            .pluck(:chat_channel_id)
            .to_set
      end
    end
  end
end
