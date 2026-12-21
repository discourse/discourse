# frozen_string_literal: true

module DiscourseEvents
  module Events
    class EventSerializer < BasicEventSerializer
      attributes :can_act_on_discourse_post_event
      attributes :can_update_attendance
      attributes :creator
      attributes :registration_form,
                 :registration_form_id,
                 :registration_revision,
                 :registration_notify,
                 :can_export_registrations
      attributes :hosts
      attributes :is_closed
      attributes :is_expired
      attributes :is_ongoing
      attributes :is_private
      attributes :is_public
      attributes :is_standalone
      attributes :minimal
      attributes :name
      attributes :post
      attributes :raw_invitees
      attributes :recurrence
      attributes :recurrence_until
      attributes :reminders
      attributes :sample_invitees
      attributes :should_display_invitees
      attributes :stats
      attributes :status
      attributes :url
      attributes :description
      attributes :description_html
      attributes :location
      attributes :location_html
      attributes :url_restates_location
      attributes :watching_invitee
      attributes :chat_enabled
      attributes :livestream
      attributes :allow_anonymous_livestream
      attributes :livestream_onebox
      attributes :livestream_url
      # TODO (martin) We need to merge this and the event channel ID which
      # comes from chat_enabled on the event, we dont need 2 channels per event
      attributes :livestream_chat_channel_id
      attributes :is_zoom_livestream
      attributes :zoom_registration_required
      attributes :recording_url
      attributes :recording_onebox
      attributes :channel
      attributes :rrule
      attributes :max_attendees
      attributes :at_capacity

      has_one :image_upload, embed: :object, serializer: UploadSerializer

      def can_export_registrations
        scope.can_export_event_registrations?(object) && object.has_registration_data?
      end

      def registration_form
        object.registration_form.slice("fields", "builtin")
      end

      def include_registration_form?
        object.registration_form.present?
      end

      def include_registration_notify?
        include_registration_form? && can_act_on_discourse_post_event
      end

      alias include_registration_form_id? include_registration_form?
      alias include_registration_revision? include_registration_form?

      def livestream_enabled
        object.livestream? && object.public_livestream_url.present?
      end

      def include_livestream_onebox?
        livestream_enabled && (!is_zoom_livestream || zoom_sdk_disabled?)
      end

      def zoom_sdk_disabled?
        object.zoom_link? && !SiteSetting.livestream_zoom_enabled
      end

      def include_livestream_chat_channel_id?
        livestream_enabled
      end

      def include_livestream_url?
        livestream_enabled && !hide_zoom_url?
      end

      def is_zoom_livestream
        return @is_zoom_livestream if defined?(@is_zoom_livestream)
        @is_zoom_livestream = object.is_zoom_livestream?
      end

      # Every Zoom livestream carries the flag, whether or not a form protects
      # it: `false` means no registration is needed, and an absent key would
      # leave the client guessing. Without it a host who removes the form from
      # a published stream loses the invitation entirely.
      def include_zoom_registration_required?
        object.livestream? && object.zoom_link?
      end

      def zoom_registration_required
        return @zoom_registration_required if defined?(@zoom_registration_required)
        @zoom_registration_required = !scope.can_join_zoom_livestream?(object)
      end

      # A withheld Zoom link is only ever withheld for a protected event. An
      # unprotected one keeps its external invitation even when the SDK is off,
      # since the local /zoom page has nothing to embed then either.
      def hide_zoom_url?
        object.requires_registration? && zoom_registration_required
      end

      # Only ever reads what the `warm_livestream_onebox` job stored. Fetching
      # here would put a blocking outbound request in the middle of
      # serialization, once per event in a list.
      def livestream_onebox
        return if !object.allowed_livestream_url?
        object.stored_onebox(:livestream_onebox, object.livestream_url)
      end

      def livestream_chat_channel_id
        object.post.topic.topic_chat_channel&.id
      end

      def channel
        ::Chat::ChannelSerializer.new(
          object.chat_channel,
          root: false,
          scope:,
          membership: object.chat_channel.membership_for(scope.current_user),
        )
      end

      def include_channel?
        object.chat_enabled && defined?(::Chat::ChannelSerializer) &&
          object.chat_channel.present? && scope.can_chat? &&
          scope.can_preview_chat_channel?(object.chat_channel)
      end

      def at_capacity
        object.at_capacity?
      end

      def can_act_on_discourse_post_event
        scope.can_act_on_discourse_post_event?(object)
      end

      def reminders
        object.parsed_reminders.map do |reminder|
          {
            value: reminder[:value].abs,
            unit: reminder[:unit],
            period: reminder[:value] > 0 ? "before" : "after",
            type: reminder[:type],
          }
        end
      end

      def is_expired
        object.expired?
      end

      def is_ongoing
        object.ongoing?
      end

      def is_public
        object.public?
      end

      def is_private
        object.private?
      end

      def is_standalone
        object.standalone?
      end

      def is_closed
        object.closed
      end

      def status
        Event.statuses[object.status]
      end

      def can_update_attendance
        scope.current_user && object.can_user_update_attendance?(scope.current_user)
      end

      def creator
        BasicUserSerializer.new(object.post.user, embed: :objects, root: false)
      end

      def hosts
        ActiveModel::ArraySerializer.new(
          object.event_hosts.map(&:user),
          each_serializer: EventHostSerializer,
          scope:,
          root: false,
        )
      end

      def stats
        EventStatsSerializer.new(object, root: false).as_json
      end

      def watching_invitee
        user = scope.current_user
        if user && can_display_current_user_invitee?(user)
          watching_invitee = Invitee.find_by(user_id: user.id, post_id: object.id)
        end

        InviteeSerializer.new(watching_invitee, root: false, scope:) if watching_invitee
      end

      def include_raw_invitees?
        can_display_invitee_details?
      end

      def sample_invitees
        invitees = object.most_likely_going
        ActiveModel::ArraySerializer.new(invitees, each_serializer: InviteeSerializer, scope:)
      end

      def include_sample_invitees?
        can_display_invitee_details?
      end

      def include_stats?
        can_display_invitee_details?
      end

      def can_display_current_user_invitee?(user)
        !object.private? || scope.can_act_on_discourse_post_event?(object) ||
          object.user_in_invited_group?(user)
      end

      def can_display_invitee_details?
        return @can_display_invitee_details if defined?(@can_display_invitee_details)
        @can_display_invitee_details = scope.can_display_invitee_details?(object)
      end

      def should_display_invitees
        (object.public? && object.invitees.exists?) ||
          (object.private? && can_display_invitee_details? && Array(object.raw_invitees).any?)
      end

      def include_url?
        object.url.present? &&
          !(hide_zoom_url? && DiscourseEvents::Livestream::ZoomUrlParser.zoom_url?(object.url))
      end

      def include_recording_url?
        object.recording_url.present?
      end

      def include_recording_onebox?
        include_recording_url?
      end

      # Stored by `warm_recording_onebox`, as with `livestream_onebox`.
      def recording_onebox
        object.stored_onebox(:recording_onebox, object.recording_link)
      end

      def include_description_html?
        object.description.present?
      end

      def description_html
        Parser.cook_inline(object.description, post: object.post)
      end

      def include_location?
        !hide_zoom_url? || (object.protected_zoom_link? && can_act_on_discourse_post_event)
      end

      def include_location_html?
        object.location.present? && include_location?
      end

      def location_html
        @location_html ||= Parser.cook_location(object.location, post: object.post)
      end

      def url_restates_location
        return false if object.location.blank?

        Parser.url_restates_location?(object.url, object.location, cooked_location: location_html)
      end
    end
  end
end
