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

      def can_create_event_registration_form?
        is_admin? || (SiteSetting.discourse_post_event_enabled && can_create_discourse_post_event?)
      end

      def can_manage_event_registration_form?(form)
        is_admin? || (can_create_event_registration_form? && form.created_by_id == user.id)
      end

      def can_see_livestream_event?(event)
        event&.livestream? && event.deleted_at.nil? && can_see?(event.post)
      end

      def can_join_zoom_livestream?(event)
        if event.requires_registration?
          authenticated? && event.registered_for_current_occurrence?(user)
        else
          authenticated? || event.allow_anonymous_livestream?
        end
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

      def can_export_event_registrations?(event)
        authenticated? && SiteSetting.discourse_events_enabled &&
          SiteSetting.discourse_post_event_enabled && event.deleted_at.nil? &&
          event.post&.topic.present? && can_see?(event.post) &&
          event.registration_host_ids.include?(user.id)
      end

      def can_receive_post_notifications?(post)
        return super unless post&.topic&.private_message?
        event_id =
          TopicCustomField.where(
            topic_id: post.topic_id,
            name: Registration::REPORT_EVENT_FIELD,
          ).pick(:value)
        return super unless event_id
        return false unless super && !user.suspended?
        event = Event.visible.find_by(id: event_id)
        event.present? && can_export_event_registrations?(event) &&
          TopicAllowedUser.exists?(topic_id: post.topic_id, user_id: user.id)
      end

      def can_remove_event_registrations?(event)
        !event.has_registration_data? || can_export_event_registrations?(event)
      end

      def can_invite_to?(object, groups = nil)
        super && !object.event_registration_report?
      end

      def can_invite_group_to_private_message?(group, topic)
        super && !topic.event_registration_report?
      end

      def can_convert_topic?(topic)
        super && !topic.event_registration_report?
      end

      def can_move_posts?(topic)
        super && !topic.event_registration_report?
      end

      def can_split_merge_topic?(topic)
        super && !topic.event_registration_report?
      end

      def can_export_entity?(entity, entity_id = nil, args = nil)
        if %w[post_event event_registrations].include?(entity)
          return false if !SiteSetting.discourse_post_event_enabled

          event_id = args&.[](:id) || args&.[]("id")
          event = DiscourseEvents::Events::Event.find_by(id: event_id)

          return false unless event
          return can_export_event_registrations?(event) if entity == "event_registrations"
          return can_act_on_discourse_post_event?(event)
        end

        super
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
