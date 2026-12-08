# frozen_string_literal: true

RSpec.describe Jobs::StreamChatChannelAiSummary do
  fab!(:user)
  fab!(:group)
  fab!(:channel, :category_channel)
  fab!(:old_message) { Fabricate(:chat_message, chat_channel: channel, message: "Old news") }
  fab!(:new_message) { Fabricate(:chat_message, chat_channel: channel, message: "Latest update") }

  before do
    enable_current_plugin
    group.add(user)
    assign_fake_provider_to(:ai_default_llm_model)
    assign_agent_to(:ai_chat_summarization_agent, [group.id])
    SiteSetting.ai_summarization_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = group.id.to_s
  end

  it "streams partial updates and a final summary scoped to the requesting user" do
    messages =
      MessageBus.track_publish("/discourse-ai/summaries/chat-channel/#{channel.id}") do
        DiscourseAi::Completions::Llm.with_prepared_responses(["**Summary:** Latest update"]) do
          described_class.new.execute(
            channel_id: channel.id,
            user_id: user.id,
            after_message_id: old_message.id,
            request_id: "req-1",
          )
        end
      end

    expect(messages).not_to be_empty
    expect(messages.map(&:user_ids).uniq).to eq([[user.id]])

    final = messages.last.data
    expect(final[:done]).to eq(true)
    expect(final[:request_id]).to eq("req-1")
    expect(final[:summary]).to eq("**Summary:** Latest update")
    expect(final[:algorithm]).to be_present
  end

  it "only includes messages after after_message_id in the prompt" do
    DiscourseAi::Completions::Llm.with_prepared_responses(
      ["Summary"],
    ) do |_spy, _endpoints, prompts|
      described_class.new.execute(
        channel_id: channel.id,
        user_id: user.id,
        after_message_id: old_message.id,
        request_id: "req-2",
      )

      prompt_text = prompts.first.messages.last[:content]
      expect(prompt_text).to include("Latest update")
      expect(prompt_text).not_to include("Old news")
    end
  end

  it "publishes an empty payload when no messages match" do
    messages =
      MessageBus.track_publish("/discourse-ai/summaries/chat-channel/#{channel.id}") do
        described_class.new.execute(
          channel_id: channel.id,
          user_id: user.id,
          after_message_id: new_message.id,
          request_id: "req-empty",
        )
      end

    expect(messages.size).to eq(1)
    expect(messages.first.data[:done]).to eq(true)
    expect(messages.first.data[:empty]).to eq(true)
    expect(messages.first.data[:request_id]).to eq("req-empty")
  end

  it "publishes a credit limit error when credits are exhausted" do
    allocation = Fabricate(:llm_credit_allocation, llm_model: LlmModel.last, daily_credits: 100)
    error = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)

    allow_any_instance_of(DiscourseAi::Summarization::FoldContent).to receive(:summarize).and_raise(
      error,
    )

    messages =
      MessageBus.track_publish("/discourse-ai/summaries/chat-channel/#{channel.id}") do
        described_class.new.execute(
          channel_id: channel.id,
          user_id: user.id,
          since: 24,
          request_id: "req-credit",
        )
      end

    expect(messages.size).to eq(1)
    payload = messages.first.data
    expect(payload[:error]).to eq(true)
    expect(payload[:error_type]).to eq("credit_limit_exceeded")
    expect(payload[:request_id]).to eq("req-credit")
    expect(payload[:done]).to eq(true)
  end

  it "publishes a generic error payload instead of hanging on unexpected errors" do
    allow_any_instance_of(DiscourseAi::Summarization::FoldContent).to receive(:summarize).and_raise(
      StandardError.new("boom"),
    )

    messages =
      MessageBus.track_publish("/discourse-ai/summaries/chat-channel/#{channel.id}") do
        described_class.new.execute(
          channel_id: channel.id,
          user_id: user.id,
          since: 24,
          request_id: "req-err",
        )
      end

    expect(messages.size).to eq(1)
    payload = messages.first.data
    expect(payload[:error]).to eq(true)
    expect(payload[:done]).to eq(true)
    expect(payload[:request_id]).to eq("req-err")
    expect(payload[:message]).to eq(I18n.t("discourse_ai.summarization.chat.error"))
  end

  it "does not publish when the user cannot request chat summaries" do
    assign_agent_to(:ai_chat_summarization_agent, [])

    messages =
      MessageBus.track_publish("/discourse-ai/summaries/chat-channel/#{channel.id}") do
        described_class.new.execute(
          channel_id: channel.id,
          user_id: user.id,
          since: 24,
          request_id: "req-unauth",
        )
      end

    expect(messages).to be_empty
  end
end
