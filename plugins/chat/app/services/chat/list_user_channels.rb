# frozen_string_literal: true

module Chat
  # List of the channels a user is tracking
  #
  # @example
  #  Chat::ListUserChannels.call(guardian:)
  #
  class ListUserChannels
    include Service::Base

    # @!method self.call(guardian:)
    #   @param [Guardian] guardian
    #   @return [Service::Base::Context]

    model :structured
    step :inject_unread_thread_overview
    step :inject_has_threads
    model :post_allowed_category_ids, optional: true

    private

    def fetch_structured(guardian:)
      ::Chat::ChannelFetcher.structured(guardian)
    end

    def inject_has_threads(structured:, guardian:)
      if guardian.anonymous?
        structured[:has_threads] = false
        return
      end

      structured[:has_threads] = ::Chat::Thread.viewable_by_user(guardian.user).exists?
    end

    def inject_unread_thread_overview(structured:, guardian:)
      if guardian.anonymous?
        structured[:unread_thread_overview] = {}
        return
      end

      channel_ids =
        structured[:public_channels].map(&:id) + structured[:direct_message_channels].map(&:id)
      structured[:unread_thread_overview] = ::Chat::TrackingStateReportQuery.call(
        guardian: guardian,
        channel_ids: channel_ids,
        include_channels: false,
        include_threads: true,
        include_read: false,
        include_last_reply_details: true,
      ).thread_unread_overview_by_channel
    end

    def fetch_post_allowed_category_ids(guardian:, structured:)
      ::Category
        .post_create_allowed(guardian)
        .where(id: structured[:public_channels].map(&:chatable_id))
        .pluck(:id)
    end
  end
end
