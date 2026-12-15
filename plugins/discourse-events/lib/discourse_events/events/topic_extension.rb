# frozen_string_literal: true

module DiscourseEvents
  module Events
    module TopicExtension
      def event_registration_report?
        private_message? && Registration.report_topic?(id)
      end

      def private_notification_title(user)
        return super unless event_registration_report?
        I18n.t("event_registration.notification_title", locale: user.effective_locale)
      end

      def move_posts(moved_by, post_ids, opts)
        ensure_event_invariants!(post_ids, opts)
        super
      end

      private

      def ensure_event_invariants!(post_ids, opts)
        incoming_posts = posts.where(id: post_ids)
        # PostMover recreates the first post, leaving submissions keyed to the old post ID.
        if Registration.exists?(event_id: incoming_posts.select(:id))
          raise ActiveRecord::RecordNotSaved,
                I18n.t("discourse_post_event.errors.models.event.cannot_move_with_registrations")
        end

        return unless SiteSetting.discourse_post_event_enabled
        return unless opts[:destination_topic_id]

        destination = Topic.find_by(id: opts[:destination_topic_id])
        return unless destination

        destination_op = destination.first_post
        destination_has_event = destination_op&.event.present?
        incoming_event_post = incoming_posts.joins(:event).order(:created_at).first

        return unless destination_has_event || incoming_event_post

        raise_event_move_error! if destination_has_event && incoming_event_post

        chronological = !!opts[:chronological_order]

        if destination_has_event && chronological
          oldest_incoming = incoming_posts.order(:created_at).first
          if oldest_incoming && oldest_incoming.created_at < destination_op.created_at
            raise_event_move_error!
          end
        end

        if incoming_event_post && !destination_has_event
          becomes_new_op =
            chronological &&
              (destination_op.nil? || incoming_event_post.created_at < destination_op.created_at)
          raise_event_move_error! unless becomes_new_op
        end
      end

      def raise_event_move_error!
        raise ActiveRecord::RecordNotSaved.new(
                I18n.t("discourse_post_event.errors.models.event.must_be_in_first_post"),
              )
      end
    end
  end
end
