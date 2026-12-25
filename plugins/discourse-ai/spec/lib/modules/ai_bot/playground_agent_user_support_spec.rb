# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::Playground do
  fab!(:claude_2) do
    Fabricate(
      :llm_model,
      provider: "anthropic",
      url: "https://api.anthropic.com/v1/messages",
      name: "claude-2",
    )
  end
  fab!(:opus_model, :anthropic_model)

  fab!(:general_agent) do
    AiAgent
      .find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::General])
      .tap do |agent|
        agent.update!(default_llm: claude_2)
        agent.ensure_user!
      end
  end
  fab!(:bot_user) do
    prepare_ai_bot_fixtures(bots: [claude_2])
    general_agent.user
  end

  fab!(:bot) do
    DiscourseAi::Agents::Bot.as(bot_user, agent: general_agent.class_instance.new, model: claude_2)
  end

  fab!(:admin) { Fabricate(:admin, refresh_auto_groups: true) }

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

  before do
    prepare_ai_bot_fixtures(bots: [claude_2])
    SiteSetting.ai_embeddings_enabled = false
    SiteSetting.ai_bot_enabled = true
  end

  after do
    # we must reset cache on agent cause data can be rolled back
    AiAgent.agent_cache.flush!
  end

  describe "agent with user support" do
    before do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_0]}"
    end

    fab!(:agent) do
      agent =
        AiAgent.create!(
          name: "Test Agent",
          description: "A test agent",
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          enabled: true,
          system_prompt: "You are a helpful bot",
        )

      agent.create_user!
      agent.update!(
        default_llm_id: claude_2.id,
        allow_chat_channel_mentions: true,
        allow_topic_mentions: true,
      )
      agent
    end

    context "with chat channels" do
      fab!(:channel, :chat_channel)

      fab!(:membership) do
        Fabricate(:user_chat_channel_membership, user: user, chat_channel: channel)
      end

      let(:guardian) { Guardian.new(user) }

      before do
        SiteSetting.ai_bot_enabled = true
        SiteSetting.chat_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_0]}"
        agent.update!(allow_chat_channel_mentions: true, default_llm_id: opus_model.id)
      end

      it "creates the reply correctly when threading is enabled" do
        channel.update!(threading_enabled: true)

        message =
          ChatSDK::Message.create(
            channel_id: channel.id,
            raw: "thread 1 message 1",
            guardian: guardian,
          )

        message =
          ChatSDK::Message.create(
            channel_id: channel.id,
            raw: "thread 1 message 2",
            in_reply_to_id: message.id,
            guardian: guardian,
          )

        thread = message.thread
        thread.update!(title: "a magic thread")

        message =
          ChatSDK::Message.create(
            channel_id: channel.id,
            raw: "thread 2 message 1",
            guardian: guardian,
          )

        message =
          ChatSDK::Message.create(
            channel_id: channel.id,
            raw: "thread 2 message 2",
            in_reply_to_id: message.id,
            guardian: guardian,
          )

        prompts = nil
        DiscourseAi::Completions::Llm.with_prepared_responses([[" ", "world"]]) do |_, _, _prompts|
          message =
            ChatSDK::Message.create(
              channel_id: channel.id,
              raw: "Hello @#{agent.user.username}",
              guardian: guardian,
            )

          prompts = _prompts
        end

        # don't start a thread cause it will get confusing
        message.reload
        expect(message.thread_id).to be_nil

        prompt = prompts[0]

        content = prompt.messages[1][:content]
        # this is fragile by design, mainly so the example can be ultra clear
        expected = <<~TEXT.strip
          You are replying inside a Discourse chat channel. Here is a summary of the conversation so far:
          {{{
          #{user.username}: Public context is scoped to the latest 40 visible source messages. Earlier public history is not included.
          (a magic thread)
          thread 1 message 1
          #{user.username}: thread 2 message 1
          }}}

          Your instructions:
          #{user.username}: Hello
        TEXT

        expect(content.strip).to eq(expected)

        reply = Chat::Message.order(:id).last
        expect(reply.message).to eq("world")
      end

      it "replies to a mention when enabled" do
        prompts = nil

        ChatSDK::Message.create(
          channel_id: channel.id,
          raw: "This is a story about stuff",
          guardian: guardian,
        )

        anthropic_info = { anthropic: { signature: "thinking-signature-123" } }
        thinking_partial =
          DiscourseAi::Completions::Thinking.new(
            message: "I should say hello",
            partial: true,
            provider_info: anthropic_info,
          )

        thinking =
          DiscourseAi::Completions::Thinking.new(
            message: "I should say hello",
            partial: false,
            provider_info: anthropic_info,
          )
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [[thinking_partial, thinking, "wo", "rld"]],
        ) do |_, _, _prompts|
          ChatSDK::Message.create(
            channel_id: channel.id,
            raw: "Hello @#{agent.user.username}",
            guardian: guardian,
          )

          prompts = _prompts
        end

        expect(prompts.length).to eq(1)
        prompt = prompts[0]

        expect(prompt.messages.length).to eq(2)
        expect(prompt.messages[1][:content]).to include("story about stuff")
        expect(prompt.messages[1][:content]).to include("Hello")

        last_message = Chat::Message.where(chat_channel_id: channel.id).order("id desc").first
        expect(last_message.message).to eq("world")
      end

      it "sends error message when credit limit is exceeded" do
        # Create allocation to include in the exception
        seeded_llm = Fabricate(:seeded_model)
        allocation =
          Fabricate(
            :llm_credit_allocation,
            llm_model: seeded_llm,
            daily_credits: 1000,
            daily_used: 1000,
          )

        # Add some chat history first (before stubbing to avoid side effects)
        ChatSDK::Message.create(
          channel_id: channel.id,
          raw: "This is some background conversation",
          guardian: guardian,
        )

        # Stub check_credits! to raise the exception (after background message is created)
        exception =
          LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)
        allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(exception)

        ChatSDK::Message.create(
          channel_id: channel.id,
          raw: "Hello @#{agent.user.username}",
          guardian: guardian,
        )

        last_message = Chat::Message.where(chat_channel_id: channel.id).order("id desc").first

        # Error message has HTML links converted to markdown for chat
        expected_message =
          I18n.t(
            "discourse_ai.llm_credit_allocation.limit_exceeded_user",
            reset_time: allocation.formatted_reset_time,
          ).gsub(%r{<a\s+href=['"]([^'"]+)['"][^>]*>([^<]+)</a>}i, '[\2](\1)')
        expect(last_message.message).to eq(expected_message)
        expect(last_message.user_id).to eq(agent.user_id)
      end

      it "sends admin error message when credit limit is exceeded for admin users" do
        # Stub external URL fetches that may be triggered by message processing
        stub_request(:get, /meta\.discourse\.org/).to_return(
          status: 200,
          body: "",
          headers: {
            "Discourse-No-Onebox" => "1",
          },
        )

        # Create allocation to include in the exception
        seeded_llm = Fabricate(:seeded_model)
        allocation =
          Fabricate(
            :llm_credit_allocation,
            llm_model: seeded_llm,
            daily_credits: 1000,
            daily_used: 1000,
          )

        admin_membership =
          Fabricate(:user_chat_channel_membership, user: admin, chat_channel: channel)
        admin_guardian = Guardian.new(admin)

        # Add some chat history first (before stubbing to avoid side effects)
        ChatSDK::Message.create(
          channel_id: channel.id,
          raw: "This is some background conversation",
          guardian: admin_guardian,
        )

        # Stub check_credits! to raise the exception (after background message is created)
        exception =
          LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)
        allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(exception)

        ChatSDK::Message.create(
          channel_id: channel.id,
          raw: "Hello @#{agent.user.username}",
          guardian: admin_guardian,
        )

        last_message = Chat::Message.where(chat_channel_id: channel.id).order("id desc").first

        # Error message has HTML links converted to markdown for chat
        expected_message =
          I18n.t(
            "discourse_ai.llm_credit_allocation.limit_exceeded_admin",
            reset_time: allocation.formatted_reset_time,
          ).gsub(%r{<a\s+href=['"]([^'"]+)['"][^>]*>([^<]+)</a>}i, '[\2](\1)')
        expect(last_message.message).to eq(expected_message)
        expect(last_message.user_id).to eq(agent.user_id)
      end
    end

    context "with chat dms" do
      fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [user, agent.user]) }

      before do
        SiteSetting.chat_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_0]}"
        agent.update!(
          allow_chat_direct_messages: true,
          allow_topic_mentions: false,
          allow_chat_channel_mentions: false,
          default_llm_id: opus_model.id,
        )
        SiteSetting.ai_bot_enabled = true
      end

      let(:guardian) { Guardian.new(user) }

      it "restores a compacted tool-heavy chat turn on the next follow-up" do
        opus_model.update!(max_prompt_tokens: 16_000)
        agent.update!(
          max_turn_tokens: 500_000,
          compression_threshold: 25,
          tools: [["Read", {}, false]],
        )
        SiteSetting.max_post_length = 100_000
        source = Fabricate(:post, user: user)
        source.update!(raw: "Record: amber inventory checked. " * 1500)
        call =
          DiscourseAi::Completions::ToolCall.new(
            name: "read",
            parameters: {
              topic_id: source.topic_id,
            },
            id: "read",
          )
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [
            call,
            "DATA READ",
            "Remember QUARTZ-OTTER-731; the read succeeded.",
            "QUARTZ-OTTER-731",
            "Still QUARTZ-OTTER-731",
          ],
        ) do |_, _, prompts, options|
          message =
            ChatSDK::Message.create(
              raw: "Remember QUARTZ-OTTER-731 and read the topic",
              channel_id: dm_channel.id,
              guardian: guardian,
            )
          message.reload
          ChatSDK::Message.create(
            raw: "What codeword?",
            channel_id: dm_channel.id,
            thread_id: message.thread_id,
            guardian: guardian,
          )
          checkpoint_reply =
            Chat::Message
              .where(chat_channel_id: dm_channel.id, user_id: agent.user_id)
              .order(:id)
              .last
          checkpoint =
            ChatMessageCustomPrompt.find_by!(message_id: checkpoint_reply.id).custom_prompt.first
          ChatSDK::Message.create(
            raw: "Repeat the codeword",
            channel_id: dm_channel.id,
            thread_id: message.thread_id,
            guardian: guardian,
          )

          expect(options.map { |option| option[:feature_name] }).to eq(
            %w[bot bot context_compression bot bot],
          )
          expect(checkpoint[6]).to include("kind" => "chat", "user_id" => user.id)
          expect(prompts.last.messages.map { |entry| entry[:content] }).to include(
            checkpoint[0],
            "Repeat the codeword",
          )
        end
      end

      it "can supply context" do
        post = Fabricate(:post, raw: "this is post content")

        prompts = nil
        message =
          DiscourseAi::Completions::Llm.with_prepared_responses(["World"]) do |_, _, _prompts|
            prompts = _prompts

            ChatSDK::Message.create(
              raw: "Hello",
              channel_id: dm_channel.id,
              context_post_ids: [post.id],
              guardian:,
            )
          end

        expect(prompts[0].messages[1][:content]).to include("this is post content")

        message.reload
        reply = ChatSDK::Thread.messages(thread_id: message.thread_id, guardian: guardian).last
        expect(reply.message).to eq("World")
        expect(reply.custom_fields).to include(
          DiscourseAi::AiBot::CHAT_MESSAGE_AI_LLM_NAME_FIELD => opus_model.display_name,
          DiscourseAi::AiBot::CHAT_MESSAGE_AI_LLM_MODEL_ID_FIELD => opus_model.id.to_s,
          DiscourseAi::AiBot::CHAT_MESSAGE_AI_AGENT_ID_FIELD => agent.id.to_s,
          DiscourseAi::AiBot::CHAT_MESSAGE_AI_AGENT_AUTHORIZATION_USER_ID_FIELD => user.id.to_s,
        )
        serialized = Chat::MessageSerializer.new(reply, scope: guardian, root: false).as_json
        expect(serialized).to include(
          ai_llm_name: opus_model.display_name,
          ai_llm_model_id: opus_model.id,
          ai_agent_id: agent.id,
        )
        expect(message.thread_id).to be_present
      end

      it "posts a visible error when no model can be resolved before scheduling" do
        agent.update!(default_llm: nil)
        SiteSetting.ai_default_llm_model = ""

        ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Hello", guardian: guardian)

        error_message = Chat::Message.where(chat_channel_id: dm_channel.id).order(:id).last
        expect(error_message.user).to eq(agent.user)
        expect(error_message.message).to include(
          I18n.t("discourse_ai.ai_bot.errors.no_model_available"),
        )
      end

      it "posts a visible error when a queued model is no longer selectable" do
        message =
          Fabricate(
            :chat_message_without_service,
            user:,
            chat_channel: dm_channel,
            message: "Hello",
          )
        SiteSetting.ai_bot_enabled_llms = claude_2.id.to_s

        expect {
          Jobs::CreateAiChatReply.new.execute(
            channel_id: dm_channel.id,
            message_id: message.id,
            agent_id: agent.id,
            llm_model_id: opus_model.id,
            model_selection_source: :request,
            authorization_user_id: user.id,
          )
        }.to change { Chat::Message.where(chat_channel_id: dm_channel.id).count }.by(1)

        error_message = Chat::Message.where(chat_channel_id: dm_channel.id).order(:id).last
        expect(error_message.user).to eq(agent.user)
        expect(error_message.message).to include(
          I18n.t("discourse_ai.ai_bot.errors.model_not_selectable"),
        )
        expect(error_message.custom_fields).not_to have_key(
          DiscourseAi::AiBot::CHAT_MESSAGE_AI_LLM_NAME_FIELD,
        )
      end

      it "posts a visible error through the captured speaker when the queued agent is disabled" do
        message =
          Fabricate(
            :chat_message_without_service,
            user:,
            chat_channel: dm_channel,
            message: "Hello",
          )
        speaker = agent.user
        Fabricate(:ai_agent, user: speaker, enabled: true)
        agent.update!(enabled: false)
        expect(speaker.reload).to be_active

        expect {
          Jobs::CreateAiChatReply.new.execute(
            channel_id: dm_channel.id,
            message_id: message.id,
            bot_user_id: speaker.id,
            agent_id: agent.id,
            llm_model_id: opus_model.id,
            authorization_user_id: user.id,
          )
        }.to change { Chat::Message.where(chat_channel_id: dm_channel.id).count }.by(1)

        error_message = Chat::Message.where(chat_channel_id: dm_channel.id).order(:id).last
        expect(error_message.user).to eq(speaker)
        expect(error_message.message).to include(
          I18n.t("discourse_ai.ai_bot.errors.invalid_agent_id"),
        )
      end

      it "creates no queued chat message when disabling the last agent deactivates its speaker" do
        message =
          Fabricate(
            :chat_message_without_service,
            user:,
            chat_channel: dm_channel,
            message: "Hello",
          )
        speaker = agent.user
        agent.update!(enabled: false)
        expect(speaker.reload).not_to be_active

        expect {
          Jobs::CreateAiChatReply.new.execute(
            channel_id: dm_channel.id,
            message_id: message.id,
            bot_user_id: speaker.id,
            agent_id: agent.id,
            llm_model_id: opus_model.id,
            authorization_user_id: user.id,
          )
        }.not_to change { Chat::Message.where(chat_channel_id: dm_channel.id).count }
      end

      it "creates no queued chat message through an explicitly inactive speaker" do
        message =
          Fabricate(
            :chat_message_without_service,
            user:,
            chat_channel: dm_channel,
            message: "Hello",
          )
        speaker = agent.user
        speaker.update!(active: false)

        expect {
          Jobs::CreateAiChatReply.new.execute(
            channel_id: dm_channel.id,
            message_id: message.id,
            bot_user_id: speaker.id,
            agent_id: agent.id,
            llm_model_id: opus_model.id,
            authorization_user_id: user.id,
          )
        }.not_to change { Chat::Message.where(chat_channel_id: dm_channel.id).count }
      end

      it "can run tools" do
        agent.update!(tools: ["Time"])

        tool_call1 =
          DiscourseAi::Completions::ToolCall.new(
            name: "time",
            id: "time",
            parameters: {
              timezone: "Buenos Aires",
            },
          )

        tool_call2 =
          DiscourseAi::Completions::ToolCall.new(
            name: "time",
            id: "time",
            parameters: {
              timezone: "Sydney",
            },
          )

        responses = [[tool_call1, tool_call2], "The time is 2023-12-14 17:24:00 -0300"]

        message =
          DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
            ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Hello", guardian: guardian)
          end

        message.reload
        expect(message.thread_id).to be_present
        reply = ChatSDK::Thread.messages(thread_id: message.thread_id, guardian: guardian).last

        expect(reply.message).to eq("The time is 2023-12-14 17:24:00 -0300")

        # it also needs to have tool details now set on message
        prompt = ChatMessageCustomPrompt.find_by(message_id: reply.id)

        expect(prompt.custom_prompt.length).to eq(5)

        # TODO in chat I am mixed on including this in the context, but I guess maybe?
        # thinking about this
      end

      it "posts an approval message for every tool awaiting approval" do
        first_target = Fabricate(:user)
        second_target = Fabricate(:user)
        agent.update!(tools: ["SuspendUser"], require_approval: true)
        DiscourseAi::Agents::Agent
          .any_instance
          .stubs(:stop_chain_on_pending_approval?)
          .returns(true)

        first_tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "suspend_user",
            id: "suspend-first",
            parameters: {
              username: first_target.username,
              duration_days: 3,
              reason: "spam",
            },
          )
        second_tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "suspend_user",
            id: "suspend-second",
            parameters: {
              username: second_target.username,
              duration_days: 3,
              reason: "spam",
            },
          )

        message =
          DiscourseAi::Completions::Llm.with_prepared_responses(
            [[first_tool_call, second_tool_call], "Both actions are awaiting approval."],
          ) { ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Suspend both", guardian:) }

        message.reload
        approval_messages =
          Chat::Message.where(chat_channel: dm_channel).where.not(blocks: nil).order(:id)
        reviewable_ids = ReviewableAiToolAction.order(:id).last(2).map(&:id)

        expect(approval_messages.count).to eq(2)
        expect(
          Chat::Message.exists?(
            chat_channel: dm_channel,
            message: "Both actions are awaiting approval.",
          ),
        ).to eq(false)
        expect(
          approval_messages.map do |approval_message|
            approval_message.blocks.first["elements"].map { |element| element["action_id"] }
          end,
        ).to eq(
          reviewable_ids.map do |reviewable_id|
            %W[
              ai_tool_approval::approve::#{reviewable_id}
              ai_tool_approval::reject::#{reviewable_id}
            ]
          end,
        )
        expect(approval_messages.map(&:thread_id)).to contain_exactly(
          message.thread_id,
          message.thread_id,
        )
      end

      it "shortens approval details that do not fit in a chat message" do
        target = Fabricate(:user)
        agent.update!(tools: ["SuspendUser"], require_approval: true)
        DiscourseAi::Agents::Agent
          .any_instance
          .stubs(:stop_chain_on_pending_approval?)
          .returns(true)
        DiscourseAi::Agents::Tools::SuspendUser
          .any_instance
          .stubs(:approval_details)
          .returns("Suspension details. " * 50)
        SiteSetting.chat_maximum_message_length = 200

        tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "suspend_user",
            id: "suspend",
            parameters: {
              username: target.username,
              duration_days: 3,
              reason: "spam",
            },
          )

        DiscourseAi::Completions::Llm.with_prepared_responses([[tool_call]]) do
          ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Suspend them", guardian:)
        end

        approval_message = Chat::Message.where(chat_channel: dm_channel).where.not(blocks: nil).sole
        reviewable = ReviewableAiToolAction.last

        expect(approval_message.message.length).to be <= 200
        expect(approval_message.message).to start_with(
          I18n.t("discourse_ai.ai_bot.chat_tool_approval.details_shortened"),
        )
        expect(
          approval_message.blocks.first["elements"].map { |element| element["action_id"] },
        ).to eq(
          %W[
            ai_tool_approval::approve::#{reviewable.id}
            ai_tool_approval::reject::#{reviewable.id}
          ],
        )
      end

      it "shows which tool is running until the answer replaces it" do
        agent.update!(tools: ["ListCategories"])
        tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "categories",
            id: "categories",
            parameters: {
            },
          )
        status =
          "_#{I18n.t("discourse_ai.ai_bot.tool_status", status: I18n.t("discourse_ai.ai_bot.tool_summary.categories"))}_"

        message = nil
        published =
          MessageBus
            .track_publish do
              DiscourseAi::Completions::Llm.with_prepared_responses(
                [tool_call, "There is one category."],
              ) do
                message =
                  ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Categories?", guardian:)
              end
            end
            .filter_map do |bus_message|
              next if !bus_message.data.is_a?(Hash)
              bus_message.data.with_indifferent_access.dig(:chat_message, :message)
            end

        expect(published).to include(status)

        replies = ChatSDK::Thread.messages(thread_id: message.reload.thread_id, guardian:)
        expect(replies.map(&:message)).to eq(["Categories?", "There is one category."])
      end

      it "can reply to a chat message" do
        message =
          DiscourseAi::Completions::Llm.with_prepared_responses(["World"]) do
            ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Hello", guardian: guardian)
          end

        message.reload
        expect(message.thread_id).to be_present

        thread_messages = ChatSDK::Thread.messages(thread_id: message.thread_id, guardian: guardian)
        expect(thread_messages.length).to eq(2)
        expect(thread_messages.last.message).to eq("World")

        4.times do |index|
          Fabricate(
            :chat_message,
            chat_channel: dm_channel,
            thread: message.thread,
            message: "request #{index}",
            user: user,
          )
          Fabricate(
            :chat_message,
            chat_channel: dm_channel,
            thread: message.thread,
            message: "response #{index}",
            user: agent.user,
          )
        end

        prompts = nil
        DiscourseAi::Completions::Llm.with_prepared_responses(
          ["World 2"],
        ) do |_response, _llm, _prompts|
          ChatSDK::Message.create(
            channel_id: dm_channel.id,
            thread_id: message.thread_id,
            raw: "Hello",
            guardian: guardian,
          )
          prompts = _prompts
        end

        expect(prompts.length).to eq(1)

        mapped =
          prompts[0]
            .messages
            .map { |m| "#{m[:type]}: #{m[:content]}" if m[:type] != :system }
            .compact
            .join("\n")
            .strip

        expected = <<~TEXT.strip
          user: Hello
          model: World
          user: request 0
          model: response 0
          user: request 1
          model: response 1
          user: request 2
          model: response 2
          user: request 3
          model: response 3
          user: Hello
        TEXT

        expect(mapped).to eq(expected)
      end
    end

    it "replies to whispers with a whisper" do
      post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(["Yes I can"]) do
        post =
          create_post(
            user: admin,
            topic_id: Fabricate(:topic_with_op).id,
            raw: "Hey @#{agent.user.username}, can you help me?",
            post_type: Post.types[:whisper],
          )
      end

      post.topic.reload
      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Yes I can")
      expect(last_post.user_id).to eq(agent.user_id)
      expect(last_post.post_type).to eq(Post.types[:whisper])
    end

    it "allows mentioning an agent that inherits the site default LLM" do
      # we still should be able to mention with no bots
      toggle_enabled_bots(bots: [])

      global_llm = assign_fake_provider_to(:ai_default_llm_model)
      agent.update!(allow_topic_mentions: true, default_llm: nil)

      post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(["Yes I can"], llm: global_llm) do
        post =
          create_post(
            user: admin,
            title: "My public topic",
            raw: "Hey @#{agent.user.username}, can you help me?",
          )
      end

      post.topic.reload
      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Yes I can")
      expect(last_post.user_id).to eq(agent.user_id)

      agent.update!(allow_topic_mentions: false)

      post =
        create_post(
          title: "My public topic ABC",
          raw: "Hey @#{agent.user.username}, can you help me?",
        )

      expect(post.topic.posts.last.post_number).to eq(1)
    end

    it "normalizes a public legacy model mention to the topic agent" do
      legacy_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, legacy_user.id)
      toggle_enabled_bots(bots: [claude_2])
      agent.update!(allow_topic_mentions: true)

      post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(["Legacy model response"]) do
        post =
          create_post(
            user: admin,
            title: "Legacy model mention",
            raw: "@#{legacy_user.username} please answer this",
            custom_fields: {
              DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
            },
          )
      end

      expect(post.mentions).to include(legacy_user.username_lower)

      response = post.topic.reload.posts.order(:post_number).last
      expect(response.raw).to eq("Legacy model response")
      expect(response.user).to eq(agent.user)
      expect(response.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "preserves the conversation model for a per-turn legacy model mention" do
      legacy_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, legacy_user.id)
      agent.update!(allow_topic_mentions: true)
      topic = Fabricate(:topic, user: admin)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = opus_model.id
      topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["One-turn legacy response"],
        llm: claude_2,
      ) { create_post(topic:, user: admin, raw: "@#{legacy_user.username} answer this turn") }

      response = topic.reload.posts.order(:post_number).last
      expect(response.raw).to eq("One-turn legacy response")
      expect(response.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        opus_model.id,
      )
    end

    it "normalizes a reply to a public legacy model post to the topic agent" do
      legacy_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, legacy_user.id)
      toggle_enabled_bots(bots: [claude_2])
      agent.update!(allow_topic_mentions: true)
      topic = Fabricate(:topic, user: admin)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.save_custom_fields
      legacy_post = Fabricate(:post, topic:, user: legacy_user)

      DiscourseAi::Completions::Llm.with_prepared_responses(["Legacy reply response"]) do
        create_post(
          user: admin,
          topic:,
          raw: "Please expand on that",
          reply_to_post_number: legacy_post.post_number,
        )
      end

      response = topic.reload.posts.order(:post_number).last
      expect(response.raw).to eq("Legacy reply response")
      expect(response.user).to eq(agent.user)
      expect(response.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "reports an unavailable public legacy model mention through the topic agent" do
      legacy_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, legacy_user.id)
      toggle_enabled_bots(bots: [opus_model])
      agent.update!(allow_topic_mentions: true)

      post =
        create_post(
          user: admin,
          title: "Unavailable legacy model mention",
          raw: "@#{legacy_user.username} please answer this",
          custom_fields: {
            DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
          },
        )

      response = post.topic.reload.posts.order(:post_number).last
      expect(response.user).to eq(agent.user)
      expect(response.raw).to include(I18n.t("discourse_ai.ai_bot.errors.model_not_selectable"))
    end

    it "allows switching models mid-conversation without changing the agent participant" do
      llm2 = Fabricate(:llm_model)
      toggle_enabled_bots(bots: [claude_2, llm2])

      post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Yes I can", "Magic Title"],
        llm: claude_2,
      ) do
        post =
          create_post(
            title: "I just made a PM",
            raw: "Hey there #{agent.user.username}, can you help me?",
            target_usernames: "#{user.username},#{agent.user.username}",
            archetype: Archetype.private_message,
            user: admin,
            custom_fields: {
              DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
              DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD => claude_2.id,
            },
          )
      end

      DiscourseAi::Completions::Llm.with_prepared_responses(["Hi from bot two"], llm: llm2) do
        create_post(
          user: admin,
          raw: "Please use the other model",
          topic_id: post.topic_id,
          ai_agent_id: agent.id,
          ai_llm_model_id: llm2.id,
        )
      end

      last_post = post.topic.reload.posts.order("id desc").first
      expect(last_post.raw).to eq("Hi from bot two")
      expect(last_post.user_id).to eq(agent.user_id)
      expect(last_post.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        llm2.id,
      )
      expect(last_post.topic.allowed_users.pluck(:user_id)).to include(agent.user_id)
    end

    it "switches the conversation agent and replaces the inherited model for a forced agent" do
      forced_model = Fabricate(:llm_model, display_name: "Forced model")
      toggle_enabled_bots(bots: [claude_2, forced_model])
      forced_agent =
        Fabricate(
          :ai_agent,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_personal_messages: true,
          default_llm: forced_model,
          force_default_llm: true,
        )
      forced_agent.ensure_user!

      topic = Fabricate(:private_message_topic, user: admin, recipient: agent.user)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = claude_2.id
      topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Forced response"],
        llm: forced_model,
      ) do
        create_post(
          topic:,
          user: admin,
          raw: "Please answer this using the selected agent",
          ai_agent_id: forced_agent.id,
        )
      end

      response = topic.reload.posts.order(:post_number).last
      expect(response.user).to eq(forced_agent.user)
      expect(response.raw).to eq("Forced response")
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD].to_i).to eq(
        forced_agent.id,
      )
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        forced_model.id,
      )
    end

    it "does not re-add a removed agent bot when the removal notice is posted" do
      agent.update!(allow_personal_messages: true)
      topic = Fabricate(:private_message_topic, user: admin, recipient: agent.user)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.save_custom_fields

      topic.remove_allowed_user(admin, agent.user)

      expect(topic.topic_allowed_users.exists?(user_id: agent.user_id)).to eq(false)
    end

    it "does not replace conversation defaults for a per-turn agent mention" do
      forced_model = Fabricate(:llm_model, display_name: "Forced model")
      toggle_enabled_bots(bots: [claude_2, forced_model])
      agent.update!(allow_topic_mentions: true)
      forced_agent =
        Fabricate(
          :ai_agent,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_topic_mentions: true,
          default_llm: forced_model,
          force_default_llm: true,
        ).tap(&:ensure_user!)
      topic = Fabricate(:topic, user: admin)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = claude_2.id
      topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["One-turn response"],
        llm: forced_model,
      ) { create_post(topic:, user: admin, raw: "@#{forced_agent.user.username} answer this turn") }

      topic.reload
      response = topic.posts.order(:post_number).last
      expect(response.user).to eq(forced_agent.user)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD].to_i).to eq(agent.id)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "preserves a deleted conversation model when another agent is mentioned for one turn" do
      mentioned_agent =
        Fabricate(
          :ai_agent,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_topic_mentions: true,
          default_llm: opus_model,
        ).tap(&:ensure_user!)
      topic = Fabricate(:topic, user: admin)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = claude_2.id
      topic.save_custom_fields
      agent.update!(default_llm: opus_model)
      claude_2.destroy!

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["One-turn replacement response"],
        llm: opus_model,
      ) do
        create_post(topic:, user: admin, raw: "@#{mentioned_agent.user.username} answer this turn")
      end

      response = topic.reload.posts.order(:post_number).last
      expect(response.raw).to eq("One-turn replacement response")
      expect(response.user).to eq(mentioned_agent.user)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD].to_i).to eq(agent.id)
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "persists a missing model default when continuing an existing agent conversation" do
      topic = Fabricate(:private_message_topic, user: admin, recipient: agent.user)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(["Normalized response"]) do
        create_post(topic:, user: admin, raw: "Continue this conversation")
      end

      expect(
        topic.reload.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i,
      ).to eq(claude_2.id)
    end

    it "continues an existing conversation with the current agent model after deleting the old model" do
      post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["ORCHID-726", "Code word"],
        llm: claude_2,
      ) do
        post =
          create_post(
            title: "Remember a code word",
            raw: "Remember ORCHID-726",
            target_usernames: agent.user.username,
            archetype: Archetype.private_message,
            user: admin,
            custom_fields: {
              DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
              DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD => claude_2.id,
            },
          )
      end

      expect(post.topic.posts.order(:post_number).last.raw).to eq("ORCHID-726")

      agent.update!(default_llm: opus_model)
      claude_2.destroy!
      toggle_enabled_bots(bots: [])

      DiscourseAi::Completions::Llm.with_prepared_responses(["ORCHID-726"], llm: opus_model) do
        create_post(topic: post.topic, user: admin, raw: "What was the code word?")
      end

      topic = post.topic.reload
      response = topic.posts.order(:post_number).last
      expect(response.raw).to eq("ORCHID-726")
      expect(response.user).to eq(agent.user)
      expect(response.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        opus_model.id,
      )
      expect(topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        opus_model.id,
      )
    end

    it "accepts a configured topic default sent back unchanged by the client" do
      selectable_model = Fabricate(:llm_model)
      toggle_enabled_bots(bots: [selectable_model])
      topic = Fabricate(:private_message_topic, user: admin, recipient: agent.user)
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD] = agent.id
      topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = claude_2.id
      topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(["Configured response"]) do
        create_post(
          topic:,
          user: admin,
          raw: "Continue with the configured model",
          ai_agent_id: agent.id,
          ai_llm_model_id: claude_2.id,
        )
      end

      response = topic.reload.posts.order(:post_number).last
      expect(response.raw).to eq("Configured response")
      expect(response.user).to eq(agent.user)
      expect(response.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "allows PMing a agent even when no particular bots are enabled" do
      SiteSetting.ai_bot_enabled = true
      toggle_enabled_bots(bots: [])
      post = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Yes I can", "Magic Title"],
        llm: claude_2,
      ) do
        post =
          create_post(
            title: "I just made a PM",
            raw: "Hey there #{agent.user.username}, can you help me?",
            target_usernames: "#{user.username},#{agent.user.username}",
            archetype: Archetype.private_message,
            user: admin,
          )
      end

      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Yes I can")
      expect(last_post.user_id).to eq(agent.user_id)

      last_post.topic.reload
      expect(last_post.topic.allowed_users.pluck(:user_id)).to include(agent.user_id)

      expect(last_post.topic.participant_count).to eq(2)

      # ensure it can be disabled
      agent.update!(allow_personal_messages: false)

      post =
        create_post(
          raw: "Hey there #{agent.user.username}, can you help me please",
          topic_id: post.topic.id,
          user: admin,
        )

      expect(post.post_number).to eq(3)
    end

    it "can tether a agent unconditionally to an llm" do
      gpt_35_turbo = Fabricate(:llm_model, name: "gpt-3.5-turbo")

      SiteSetting.ai_bot_enabled = true
      toggle_enabled_bots(bots: [gpt_35_turbo, claude_2])

      post = nil
      agent.update!(force_default_llm: true, default_llm_id: gpt_35_turbo.id)

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Yes I can", "Magic Title"],
        llm: gpt_35_turbo,
      ) do
        post =
          create_post(
            title: "I just made a PM",
            raw: "hello world",
            target_usernames: "#{user.username},#{agent.user.username}",
            archetype: Archetype.private_message,
            user: admin,
            custom_fields: {
              "ai_agent_id" => agent.id,
            },
          )
      end

      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Yes I can")
      expect(last_post.user_id).to eq(agent.user_id)

      expect(last_post.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_NAME_FIELD]).to eq(
        gpt_35_turbo.display_name,
      )
    end

    it "picks the correct llm for agent in PMs" do
      gpt_35_turbo = Fabricate(:llm_model, name: "gpt-3.5-turbo")

      # If you start a PM with GPT 3.5 bot, replies should come from it, not from Claude
      SiteSetting.ai_bot_enabled = true
      toggle_enabled_bots(bots: [gpt_35_turbo, claude_2])

      post = nil
      messages = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Yes I can", "Magic Title"],
        llm: gpt_35_turbo,
      ) do
        messages =
          MessageBus.track_publish do
            post =
              create_post(
                title: "I just made a PM",
                raw: "Hey @#{agent.user.username}, can you help me?",
                target_usernames: "#{user.username},#{agent.user.username}",
                archetype: Archetype.private_message,
                user: admin,
                custom_fields: {
                  DiscourseAi::AiBot::TOPIC_AI_AGENT_ID_FIELD => agent.id,
                  DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD => gpt_35_turbo.id,
                },
              )
          end
      end

      title_update_message =
        messages.find { |m| m.channel == "/discourse-ai/ai-bot/topic/#{post.topic.id}" }

      expect(title_update_message.data).to eq({ title: "Magic Title" })
      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Yes I can")
      expect(last_post.user_id).to eq(agent.user_id)

      last_post.topic.reload
      expect(last_post.topic.allowed_users.pluck(:user_id)).to include(agent.user_id)

      # does not reply if replying directly to a user
      # nothing is mocked, so this would result in HTTP error
      # if we were going to reply
      create_post(
        raw: "Please ignore this bot, I am replying to a user",
        topic: post.topic,
        user: admin,
        reply_to_post_number: post.post_number,
      )

      # replies as correct agent if replying direct to agent
      DiscourseAi::Completions::Llm.with_prepared_responses(["Another reply"], llm: gpt_35_turbo) do
        create_post(
          raw: "Please ignore this bot, I am replying to a user",
          topic: post.topic,
          user: admin,
          reply_to_post_number: last_post.post_number,
        )
      end

      last_post = post.topic.posts.order(:post_number).last
      expect(last_post.raw).to eq("Another reply")
      expect(last_post.user_id).to eq(agent.user_id)
    end
  end
end
