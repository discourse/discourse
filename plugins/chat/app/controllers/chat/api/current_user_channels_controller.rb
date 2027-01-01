# frozen_string_literal: true

class Chat::Api::CurrentUserChannelsController < Chat::ApiController
  def index
    Chat::ListUserChannels.call(service_params) do
      on_success do |structured:, joinable_channel_ids:|
        render_serialized(
          structured,
          Chat::ChannelIndexSerializer,
          root: false,
          joinable_channel_ids: joinable_channel_ids,
        )
      end
      on_failure { render(json: failed_json, status: :unprocessable_entity) }
    end
  end

  private

  def allow_anonymous_public_chat_access?
    anonymous_public_chat_access_enabled?
  end
end
