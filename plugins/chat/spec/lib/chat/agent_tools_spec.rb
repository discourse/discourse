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

  describe Chat::AgentTools::SendChatMessage do
    it "sends a message as the requester in a private conversation and refuses shared or restricted contexts" do
      ctx = private_context
      draft =
        Chat::Draft.create!(user:, chat_channel: channel, data: { message: "Unsent draft" }.to_json)
      expect(described_class.name).to eq("chat_message_create")
      expect(described_class.available_for_context?(ctx)).to eq(true)

      result =
        described_class.new(
          { channel_id: channel.id, message: "Hello from agent" },
          bot_user: Discourse.system_user,
          llm: nil,
          context: ctx,
        ).invoke

      created = Chat::Message.find(result[:id])
      expect(created.user_id).to eq(user.id)
      expect(created.chat_channel_id).to eq(channel.id)
      expect(created.message).to eq("Hello from agent")
      expect(Chat::Draft.exists?(id: draft.id)).to eq(true)

      private_channel = Fabricate(:private_category_channel)
      expect(
        described_class.new(
          { channel_id: private_channel.id, message: "Blocked" },
          bot_user: Discourse.system_user,
          llm: nil,
          context: ctx,
        ).invoke[
          :status
        ],
      ).to eq("error")

      shared = public_context
      expect(described_class.available_for_context?(shared)).to eq(false)
      expect(
        described_class.new(
          { channel_id: channel.id, message: "Blocked in shared" },
          bot_user: Discourse.system_user,
          llm: nil,
          context: shared,
        ).invoke,
      ).to eq(
        status: "error",
        error: I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"),
      )
    end

    it "does not queue an AI reply loop when sending to a bot DM and enforces chat rate limits" do
      SiteSetting.discourse_ai_enabled = true
      SiteSetting.ai_bot_enabled = true
      SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:trust_level_0].to_s
      Group.refresh_automatic_groups!(:trust_level_0)
      llm_model = Fabricate(:fake_model)
      SiteSetting.ai_default_llm_model = "custom:#{llm_model.id}"
      agent =
        AiAgent.create!(
          name: "ChatLoopTestAgent",
          description: "Test",
          system_prompt: "Test",
          default_llm_id: llm_model.id,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_chat_direct_messages: true,
        )
      agent.ensure_user!
      dm_channel = Fabricate(:direct_message_channel, users: [user, agent.user])

      expect do
        Chat::CreateMessage.call(
          params: {
            chat_channel_id: dm_channel.id,
            message: "Direct user message",
          },
          guardian: user.guardian,
        )
      end.to change { Jobs::CreateAiChatReply.jobs.size }.by(1)

      expect do
        result =
          described_class.new(
            { channel_id: dm_channel.id, message: "Hello bot" },
            bot_user: agent.user,
            llm: nil,
            context: private_context,
          ).invoke
        expect(Chat::Message.find(result[:id]).user_id).to eq(user.id)
      end.not_to change { Jobs::CreateAiChatReply.jobs.size }

      ctx = private_context
      begin
        RateLimiter.enable
        SiteSetting.chat_allowed_messages_for_other_trust_levels = 1
        expect(
          described_class.new(
            { channel_id: channel.id, message: "First allowed" },
            bot_user: Discourse.system_user,
            llm: nil,
            context: ctx,
          ).invoke,
        ).to include(channel_id: channel.id)

        expect do
          limited =
            described_class.new(
              { channel_id: channel.id, message: "Rate limited" },
              bot_user: Discourse.system_user,
              llm: nil,
              context: ctx,
            ).invoke
          expect(limited[:status]).to eq("error")
        end.not_to change(Chat::Message, :count)
      ensure
        RateLimiter.disable
      end
    end
  end
end
