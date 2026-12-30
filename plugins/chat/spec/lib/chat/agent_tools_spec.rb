# frozen_string_literal: true

return if !defined?(DiscourseAi)

describe Chat::AgentTools do
  fab!(:user)
  fab!(:channel, :chat_channel)
  fab!(:first_message) do
    Fabricate(:chat_message, chat_channel: channel, user:, message: "First message")
  end
  fab!(:second_message) do
    Fabricate(:chat_message, chat_channel: channel, user:, message: "Second message")
  end

  before do
    SiteSetting.discourse_ai_enabled = true
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    channel.add(user)
  end

  def private_context
    pm =
      Fabricate(
        :private_message_topic,
        user:,
        topic_allowed_users: [
          Fabricate.build(:topic_allowed_user, user:),
          Fabricate.build(:topic_allowed_user, user: Discourse.system_user),
        ],
      )
    DiscourseAi::Agents::BotContext.new(user:, topic: pm, messages: [])
  end

  def public_context
    DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])
  end

  def mcp_request_context
    instance_double(DiscourseMcp::RequestContext, user:, guardian: user.guardian)
  end

  describe Chat::AgentTools::ListChatChannels do
    it "matches MCP channels in a private conversation and refuses shared conversations" do
      expect(described_class.name).to eq("chat_channel_list")

      ctx = private_context
      expect(described_class.available_for_context?(ctx)).to eq(true)

      agent_result =
        described_class.new({}, bot_user: Discourse.system_user, llm: nil, context: ctx).invoke
      mcp_result =
        Chat::McpTools::ListChannels.call(
          arguments: {
          },
          request_context: mcp_request_context,
        ).fetch(:structuredContent)

      expect(agent_result).to eq(mcp_result)
      expect(agent_result[:channels].pluck(:id)).to eq([channel.id])

      shared = public_context
      expect(described_class.available_for_context?(shared)).to eq(false)
      expect(
        described_class.new({}, bot_user: Discourse.system_user, llm: nil, context: shared).invoke,
      ).to eq(
        status: "error",
        error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
      )
    end
  end

  describe Chat::AgentTools::GetChatMessages do
    it "matches MCP messages in a private conversation without changing read or viewed state, and refuses shared conversations" do
      expect(described_class.name).to eq("discourse_get_chat_messages")
      previous_viewed_at = 2.days.ago.change(usec: 0)
      membership = channel.membership_for(user)
      membership.update!(last_read_message_id: first_message.id, last_viewed_at: previous_viewed_at)
      previous_channel_id = channel.id + 999
      user.upsert_custom_fields(Chat::LAST_CHAT_CHANNEL_ID => previous_channel_id)

      ctx = private_context
      expect(described_class.available_for_context?(ctx)).to eq(true)

      params = {
        channel_id: channel.id,
        page_size: 1,
        target_message_id: first_message.id,
        direction: "future",
      }
      agent_result =
        described_class.new(params, bot_user: Discourse.system_user, llm: nil, context: ctx).invoke

      expect(agent_result[:messages].pluck(:id)).to eq([second_message.id])
      expect(membership.reload.last_read_message_id).to eq(first_message.id)
      expect(membership.last_viewed_at.change(usec: 0)).to eq(previous_viewed_at)
      expect(user.reload.custom_fields[Chat::LAST_CHAT_CHANNEL_ID]).to eq(previous_channel_id)

      mcp_result =
        Chat::McpTools::ListMessages.call(
          arguments: params.stringify_keys,
          request_context: mcp_request_context,
        ).fetch(:structuredContent)

      expect(agent_result).to eq(mcp_result)

      shared = public_context
      expect(described_class.available_for_context?(shared)).to eq(false)
      expect(
        described_class.new(
          params,
          bot_user: Discourse.system_user,
          llm: nil,
          context: shared,
        ).invoke,
      ).to eq(
        status: "error",
        error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
      )
    end

    it "returns an error when the requester cannot view the channel" do
      private_channel = Fabricate(:private_category_channel)
      result =
        described_class.new(
          { channel_id: private_channel.id },
          bot_user: Discourse.system_user,
          llm: nil,
          context: private_context,
        ).invoke

      expect(result[:status]).to eq("error")
    end
  end
end
