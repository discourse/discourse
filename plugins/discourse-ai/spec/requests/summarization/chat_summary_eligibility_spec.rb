# frozen_string_literal: true

RSpec.describe Chat::Api::ChannelMessagesController do
  fab!(:current_user, :user)
  fab!(:group)

  before do
    enable_current_plugin

    group.add(current_user)

    assign_fake_provider_to(:ai_default_llm_model)
    SiteSetting.ai_summarization_enabled = true

    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = group.id
    sign_in(current_user)
  end

  describe "#index" do
    fab!(:channel, :category_channel)

    before { assign_agent_to(:ai_chat_summarization_agent, [group.id]) }

    it "requires more than 50 messages today in the viewer's time zone" do
      freeze_time(Time.utc(2026, 6, 12, 16, 30))
      current_user.user_option.update!(timezone: "Australia/Brisbane")
      channel.chat_messages.insert_all!(
        Array.new(50) do
          {
            user_id: current_user.id,
            last_editor_id: current_user.id,
            message: "Today",
            created_at: 1.hour.ago,
          }
        end,
      )
      message =
        channel.chat_messages.create!(
          user: current_user,
          message: "Yesterday",
          created_at: 3.hours.ago,
        )

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(false)

      message.update!(created_at: 30.minutes.ago)

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(true)

      message.trash!

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(false)
    end

    it "requires messages spanning more than 24 hours when the channel is quiet" do
      freeze_time
      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(false)

      channel.chat_messages.create!(
        user: current_user,
        message: "First message",
        created_at: 24.hours.ago,
      )
      channel.chat_messages.create!(user: current_user, message: "Latest message")

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(false)

      channel.chat_messages.create!(
        user: current_user,
        message: "An older message",
        created_at: 25.hours.ago,
      )

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(true)
    end

    it "requires access to both the channel and the chat summarization agent" do
      private_channel = Fabricate(:private_category_channel)

      get "/chat/api/channels/#{private_channel.id}/messages.json"
      expect(response.status).to eq(403)

      assign_agent_to(:ai_chat_summarization_agent, [])

      get "/chat/api/channels/#{channel.id}/messages.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["meta"]).not_to have_key("can_summarize_chat")
    end

    it "includes eligibility when jumping to a date and omits it from pagination" do
      first_message =
        channel.chat_messages.create!(
          user: current_user,
          message: "First message",
          created_at: 2.days.ago,
        )
      latest_message = channel.chat_messages.create!(user: current_user, message: "Latest message")

      get "/chat/api/channels/#{channel.id}/messages.json",
          params: {
            target_date: first_message.created_at.iso8601,
            direction: "future",
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("meta", "can_summarize_chat")).to eq(true)

      { "past" => latest_message.id, "future" => first_message.id }.each do |direction, target_id|
        get "/chat/api/channels/#{channel.id}/messages.json",
            params: {
              direction:,
              target_message_id: target_id,
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["meta"]).not_to have_key("can_summarize_chat")
      end
    end
  end
end
