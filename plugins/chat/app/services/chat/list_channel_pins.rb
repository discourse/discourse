# frozen_string_literal: true

module Chat
  class ListChannelPins
    include Service::Base

    params do
      attribute :channel_id, :integer

      validates :channel_id, presence: true
    end

    model :channel
    policy :can_view_channel
    model :membership, optional: true
    model :pins, optional: true

    private

    def fetch_channel(params:)
      Chat::Channel.find_by(id: params.channel_id)
    end

    def can_view_channel(guardian:, channel:)
      guardian.can_join_chat_channel?(channel) ||
        guardian.can_preview_anonymous_public_chat_channel?(channel)
    end

    def fetch_membership(channel:, guardian:)
      channel.membership_for(guardian.user)
    end

    def fetch_pins(channel:, guardian:)
      user_includes =
        if SiteSetting.enable_user_status
          %i[user_status user_option flair_group primary_group]
        else
          %i[user_option flair_group primary_group]
        end

      pins = Chat::PinnedMessage.for_channel(channel)
      pins = pins.excluding_deleted_threads if !guardian.can_moderate_chat?(channel.chatable)

      # timeline order (oldest message first), so the list reads like the channel
      pins =
        pins.reorder(chat_message_id: :asc).includes(
          chat_message: [
            :revisions,
            :bookmarks,
            { uploads: { optimized_videos: :optimized_upload } },
            { chat_channel: :chatable },
            :thread,
            { user: user_includes },
            { user_mentions: { user: user_includes } },
            { reactions: :user },
            { in_reply_to: [:user] },
          ],
        )

      if guardian.can_moderate_chat?(channel.chatable)
        pins = pins.to_a
        Chat::MessagesQuery.preload_moderator_in_reply_to(pins.filter_map(&:chat_message), channel)
      end

      pins
    end
  end
end
