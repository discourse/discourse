# frozen_string_literal: true

RSpec.describe DiscourseAi::Summarization::ChatSummaryController do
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

  describe "#show" do
    context "when the user can join the channel" do
      fab!(:channel, :category_channel)
      fab!(:old_message) { Fabricate(:chat_message, chat_channel: channel, message: "Earlier") }
      fab!(:message) { Fabricate(:chat_message, chat_channel: channel, message: "Recent") }

      before { assign_agent_to(:ai_chat_summarization_agent, [group.id]) }

      it "returns a summary for a time window" do
        summary = "This is a summary"

        DiscourseAi::Completions::Llm.with_prepared_responses([summary]) do
          post "/discourse-ai/summarization/channels/#{channel.id}.json", params: { since: 6 }

          expect(response.status).to eq(200)
          expect(response.parsed_body["summary"]).to eq(summary)
          expect(response.parsed_body["algorithm"]).to be_present
        end
      end

      it "returns a summary for messages after after_message_id" do
        summary = "Summary since last visit"

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [summary],
        ) do |_spy, _endpoints, prompts|
          post "/discourse-ai/summarization/channels/#{channel.id}.json",
               params: {
                 after_message_id: old_message.id,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body["summary"]).to eq(summary)
          expect(prompts.first.messages.last[:content]).to include("Recent")
          expect(prompts.first.messages.last[:content]).not_to include("Earlier")
        end
      end

      it "enqueues a streaming job when stream=true" do
        expect_enqueued_with(
          job: :stream_chat_channel_ai_summary,
          args: {
            channel_id: channel.id,
            user_id: current_user.id,
            since: nil,
            after_message_id: old_message.id,
            request_id: "req-123",
          },
        ) do
          post "/discourse-ai/summarization/channels/#{channel.id}.json",
               params: {
                 after_message_id: old_message.id,
                 stream: true,
                 request_id: "req-123",
               }
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body["success"]).to eq("OK")
        expect(response.parsed_body["request_id"]).to eq("req-123")
        expect(response.parsed_body["message_bus_last_id"]).to be_a(Integer)
      end

      it "returns an empty response immediately without enqueueing when there are no messages" do
        expect_not_enqueued_with(job: :stream_chat_channel_ai_summary) do
          post "/discourse-ai/summarization/channels/#{channel.id}.json",
               params: {
                 after_message_id: message.id,
                 stream: true,
               }
        end

        expect(response.status).to eq(200)
        expect(response.parsed_body["empty"]).to eq(true)
        expect(response.parsed_body["done"]).to eq(true)
        expect(response.parsed_body["summary"]).to eq(
          I18n.t("discourse_ai.summarization.chat.no_targets"),
        )
      end

      it "returns 400 for invalid parameters" do
        post "/discourse-ai/summarization/channels/#{channel.id}.json", params: { since: 999 }
        expect(response.status).to eq(400)

        post "/discourse-ai/summarization/channels/#{channel.id}.json",
             params: {
               after_message_id: 0,
             }
        expect(response.status).to eq(400)
      end

      it "returns 403 when the user is not allowed to use the chat summarization agent" do
        assign_agent_to(:ai_summarization_agent, [group.id])
        assign_agent_to(:ai_chat_summarization_agent, [])

        post "/discourse-ai/summarization/channels/#{channel.id}.json", params: { since: 6 }

        expect(response.status).to eq(403)
      end
    end

    context "when the user is not allowed to join the channel" do
      fab!(:channel, :private_category_channel)

      it "returns a 403" do
        post "/discourse-ai/summarization/channels/#{channel.id}", params: { since: 6 }

        expect(response.status).to eq(403)
      end
    end
  end
end
