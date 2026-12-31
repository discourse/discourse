# frozen_string_literal: true

RSpec.describe DiscourseAi::AiBot::Playground do
  subject(:playground) { described_class.new(bot) }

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
  fab!(:pm) do
    Fabricate(
      :private_message_topic,
      title: "This is my special PM",
      user: user,
      topic_allowed_users: [
        Fabricate.build(:topic_allowed_user, user: user),
        Fabricate.build(:topic_allowed_user, user: bot_user),
      ],
    )
  end
  fab!(:first_post) do
    Fabricate(:post, topic: pm, user: user, post_number: 1, raw: "This is a reply by the user")
  end
  fab!(:second_post) do
    Fabricate(:post, topic: pm, user: bot_user, post_number: 2, raw: "This is a bot reply")
  end
  fab!(:third_post) do
    Fabricate(
      :post,
      topic: pm,
      user: user,
      post_number: 3,
      raw: "This is a second reply by the user",
    )
  end

  before do
    prepare_ai_bot_fixtures(bots: [claude_2])
    SiteSetting.ai_embeddings_enabled = false
    SiteSetting.ai_bot_enabled = true
  end

  after do
    # we must reset cache on agent cause data can be rolled back
    AiAgent.agent_cache.flush!
  end

  it "publishes a terminal tool's custom reply even with thinking enabled" do
    agent =
      AiAgent.find(
        DiscourseAi::Agents::Agent.system_agents.fetch(DiscourseAi::Agents::ShortSummarizer),
      )
    agent.update!(show_thinking: true)
    summary_bot =
      DiscourseAi::Agents::Bot.as(bot_user, agent: agent.class_instance.new, model: claude_2)
    summary = "Developers share tips on formatting summaries."
    call =
      DiscourseAi::Completions::ToolCall.new(
        name: "set_topic_summary",
        id: "summary_1",
        parameters: {
          summary:,
        },
      )
    DiscourseAi::Completions::Llm.with_prepared_responses([call]) do
      reply = described_class.new(summary_bot).reply_to(third_post, stream_reply: false)
      expect(reply.raw).to end_with("</details>\n\n#{summary}")
    end
  end

  it "keeps visible text alongside a tool when another provider returns an empty follow-up" do
    agent = Fabricate(:ai_agent, tools: ["ListCategories"], show_thinking: false)
    agent_bot =
      DiscourseAi::Agents::Bot.as(bot_user, agent: agent.class_instance.new, model: claude_2)
    call = DiscourseAi::Completions::ToolCall.new(name: "discourse_category_list", id: "list")
    answer = "The meeting is scheduled for Tuesday."
    DiscourseAi::Completions::Llm.with_prepared_responses([[answer, call], ""]) do
      reply = described_class.new(agent_bot).reply_to(third_post, stream_reply: false)
      expect(reply.raw.strip).to eq(answer)
      expect(reply.post_custom_prompt.custom_prompt.last.first).to eq(answer)
    end
  end

  describe "#reply_to with Responses" do
    fab!(:model) do
      Fabricate(:llm_model, provider: "open_ai", url: "https://api.openai.com/v1/responses")
    end
    fab!(:agent) { Fabricate(:ai_agent, tools: ["ListCategories"], show_thinking: true) }
    let(:bot) do
      DiscourseAi::Agents::Bot.as(bot_user, agent: agent.class_instance.new, model: model)
    end
    let(:commentary) do
      {
        type: "message",
        id: "msg_1",
        role: "assistant",
        phase: "commentary",
        content: [{ type: "output_text", text: "{}" }],
      }
    end
    let(:call) do
      {
        type: "function_call",
        id: "fc_1",
        call_id: "call_1",
        name: "discourse_category_list",
        arguments: "{}",
      }
    end
    let(:search) do
      { type: "web_search_call", id: "ws_1", action: { type: "search", query: "Categories" } }
    end
    let(:reasoning) { { type: "reasoning", id: "rs_1", encrypted_content: "first", summary: [] } }
    let(:after_search) { reasoning.merge(id: "rs_2", encrypted_content: "second") }
    let(:tool_stream) do
      stream(
        { type: "response.output_item.done", item: reasoning },
        { type: "response.output_item.added", item: commentary.merge(content: []) },
        { type: "response.output_text.delta", item_id: commentary[:id], delta: "{}" },
        { type: "response.output_item.done", item: commentary },
        { type: "response.output_item.done", item: search },
        { type: "response.output_item.done", item: after_search },
        { type: "response.output_item.added", item: call.merge(arguments: "") },
        { type: "response.output_item.done", item: call },
        { type: "response.completed", response: { status: "completed" } },
      )
    end

    def incomplete(reason)
      {
        type: "response.incomplete",
        response: {
          status: "incomplete",
          incomplete_details: {
            reason:,
          },
        },
      }
    end

    def stream(*events)
      events.map { |event| "data: #{event.to_json}\n\n" }.join
    end

    it "replays commentary and the tool exchange once without posting commentary" do
      agent.update!(show_thinking: false)
      answer =
        stream(
          {
            type: "response.output_item.added",
            output_index: 0,
            item: {
              type: "message",
              id: "msg_2",
              phase: "final_answer",
            },
          },
          {
            type: "response.output_text.delta",
            output_index: 0,
            item_id: "msg_2",
            delta: "The answer",
          },
          { type: "response.completed", response: { status: "completed" } },
        )
      inputs = []
      stub_request(:post, model.url).to_return do |request|
        inputs << JSON.parse(request.body, symbolize_names: true)[:input]
        { body: inputs.size == 1 ? tool_stream : answer }
      end

      reply = playground.reply_to(third_post, stream_reply: false)

      expect(reply.raw).to eq("The answer")
      expect(reply.post_custom_prompt.custom_prompt.map { |entry| entry[2] }).to eq(
        ["tool_call", "tool", nil],
      )
      expect(reply.post_custom_prompt.custom_prompt.last[4]).to be_nil
      follow_up = Fabricate(:post, topic: pm, user: user, raw: "Tell me more")
      playground.reply_to(follow_up, stream_reply: false)

      expect(inputs.size).to eq(3)
      inputs
        .drop(1)
        .each do |input|
          items = input.select { |item| item[:type] }
          expect(items).to match(
            [
              reasoning,
              commentary,
              search,
              after_search,
              call,
              a_hash_including(type: "function_call_output", call_id: call[:call_id]),
            ],
          )
        end
    end

    it "does not create a post from tool details when the follow-up has no final answer" do
      answer = stream({ type: "response.completed", response: { status: "completed" } })
      stub_request(:post, model.url).to_return({ body: tool_stream }, { body: answer })

      expect { playground.reply_to(third_post, stream_reply: false) }.not_to change(Post, :count)
    end

    it "does not post or forward an incomplete answer after a tool call" do
      answer =
        stream(
          { type: "response.output_text.delta", delta: "Partial answer" },
          incomplete("max_messages"),
        )
      stub_request(:post, model.url).to_return({ body: tool_stream }, { body: answer })
      forwarded = +""

      expect {
        playground.reply_to(third_post, stream_reply: false) { |text| forwarded << text }
      }.not_to change(Post, :count)
      expect(forwarded).to be_empty
      expect(AiApiAuditLog.last).to have_attributes(
        stop_reason: "max_messages",
        completion_state: AiApiAuditLog::CompletionState::TRUNCATED,
      )
    end

    it "keeps approval cards but not partial text when the follow-up is incomplete" do
      topic = Fabricate(:topic)
      agent.update!(tools: ["CloseTopic"], require_approval: true)
      close =
        call.merge(
          name: "discourse_set_topic_closed",
          arguments: { topic_id: topic.id, closed: true, reason: "Resolved" }.to_json,
        )
      request =
        stream(
          { type: "response.output_item.added", item: close.merge(arguments: "") },
          { type: "response.output_item.done", item: close },
          { type: "response.completed", response: { status: "completed" } },
        )
      partial = "Unfinished answer"
      answer =
        stream({ type: "response.output_text.delta", delta: partial }, incomplete("max_messages"))
      stub_request(:post, model.url).to_return({ body: request }, { body: answer })

      reply = playground.reply_to(third_post, stream_reply: false)

      reviewable = ReviewableAiToolAction.sole
      expect(reply.raw).to include("data-ai-tool-approval-reviewable-id='#{reviewable.id}'")
      expect(reply.raw).not_to include(partial)
      expect(reply.post_custom_prompt.custom_prompt.map { |entry| entry[2] }).to eq(
        ["tool_call", "tool", nil],
      )
      expect(reply.post_custom_prompt.custom_prompt.last.first).to eq(reply.raw)
    end

    it "keeps the card when the next completion exceeds the credit limit" do
      topic = Fabricate(:topic)
      agent.update!(tools: ["CloseTopic"], require_approval: true)
      close =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_set_topic_closed",
          id: "close",
          parameters: {
            topic_id: topic.id,
            closed: true,
            reason: "Resolved",
          },
        )
      error = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation: nil)
      DiscourseAi::Completions::Llm.with_prepared_responses([close, error]) do
        playground.reply_to(third_post, stream_reply: false)
      end
      reply = pm.posts.order(:post_number).last
      expect(reply.raw).to include(
        "data-ai-tool-approval-reviewable-id='#{ReviewableAiToolAction.sole.id}'",
      )
    end

    it "labels a token-limited public answer instead of silently dropping it" do
      source = Fabricate(:post, user: user)
      text = "Here are the first two steps."
      answer =
        stream({ type: "response.output_text.delta", delta: text }, incomplete("max_output_tokens"))
      stub_request(:post, model.url).to_return(body: answer)

      reply = playground.reply_to(source)

      expect(reply.raw).to eq("#{text}\n\n#{I18n.t("discourse_ai.ai_bot.reply_truncated")}")
    end

    it "finishes a commentary-only PM with a retry notice rather than a blank post" do
      answer =
        stream(
          { type: "response.output_item.added", item: commentary.merge(content: []) },
          { type: "response.output_text.delta", item_id: commentary[:id], delta: "{}" },
          { type: "response.output_item.done", item: commentary },
          incomplete("max_messages"),
        )
      stub_request(:post, model.url).to_return(body: answer)

      reply = playground.reply_to(third_post)

      expect(reply.reload.raw).to eq(I18n.t("discourse_ai.ai_bot.reply_incomplete"))
    end

    it "shows an incomplete reply notice when the stream ends without a final event" do
      answer = stream({ type: "response.output_text.delta", delta: "Unfinished" })
      stub_request(:post, model.url).to_return(body: answer)

      reply = playground.reply_to(third_post)

      expect(reply.reload.raw).to eq(I18n.t("discourse_ai.ai_bot.reply_incomplete"))
    end

    it "does not publish failed response text as a completed answer" do
      answer =
        stream(
          { type: "response.output_text.delta", delta: "Unfinished" },
          { type: "response.failed", response: { status: "failed" } },
        )
      stub_request(:post, model.url).to_return(body: answer)

      expect { playground.reply_to(third_post, stream_reply: false) }.not_to change(Post, :count)
      expect(AiApiAuditLog.last).to have_attributes(stop_reason: "failed", response_status: 200)
      expect(AiApiAuditLog.failed_requests).to include(AiApiAuditLog.last)
    end

    it "never executes or follows up on an unfinished tool call" do
      answer =
        stream(
          { type: "response.output_item.done", item: reasoning },
          {
            type: "response.output_item.added",
            item: call.merge(arguments: "", status: "in_progress"),
          },
          { type: "response.function_call_arguments.delta", delta: "{" },
          incomplete("max_output_tokens"),
        )
      stub_request(:post, model.url).to_return(body: answer)

      reply = playground.reply_to(third_post)

      expect(WebMock).to have_requested(:post, model.url).once
      expect(reply.post_custom_prompt).to be_nil
      expect(reply.raw).to eq(I18n.t("discourse_ai.ai_bot.reply_incomplete"))
    end
  end

  describe "#reply_to context preservation" do
    it "preserves the full tool-heavy PM turn without unnecessary compaction" do
      first_post.update!(raw: "Remember QUARTZ-OTTER-731")
      large_result = "Record: amber inventory checked. " * 2000
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          %w[{"arguments":{}} read tool_call read],
          [large_result, "read", "tool", "read"],
          ["DATA READ", bot_user.username],
        ],
      )
      claude_2.update!(max_prompt_tokens: 200_000)
      agent_record =
        Fabricate(:ai_agent, max_turn_tokens: 4000, compression_threshold: 50, tools: [])
      preserving_bot =
        DiscourseAi::Agents::Bot.as(
          bot_user,
          agent: agent_record.class_instance.new,
          model: claude_2,
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["QUARTZ-OTTER-731"],
      ) do |canned, _, prompts|
        reply =
          described_class.new(preserving_bot).reply_to(
            third_post,
            stream_reply: false,
            auto_set_title: false,
          )

        expect(reply.raw).to eq("QUARTZ-OTTER-731")
        expect(canned.completions).to eq(1)
        expect(prompts.first.messages.map { |message| message[:content] }).to include(
          first_post.raw,
          large_result,
          third_post.raw,
        )
        expect(prompts.first.skip_trim).to eq(true)
      end
    end

    it "persists and restores a validated checkpoint on a subsequent PM turn" do
      first_post.update!(raw: "Remember QUARTZ-OTTER-731")
      large_result = "Record: amber inventory checked. " * 1600
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          %w[{"arguments":{}} read tool_call read],
          [large_result, "read", "tool", "read"],
          ["DATA READ", bot_user.username],
        ],
      )
      claude_2.update!(max_prompt_tokens: 16_000)
      agent_record =
        Fabricate(
          :ai_agent,
          max_turn_tokens: 4000,
          compression_threshold: 50,
          tools: [["ListCategories", {}, true]],
          forced_tool_count: 2,
        )
      preserving_bot =
        DiscourseAi::Agents::Bot.as(
          bot_user,
          agent: agent_record.class_instance.new,
          model: claude_2,
        )
      preserving_playground = described_class.new(preserving_bot)

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [
          "Remember QUARTZ-OTTER-731; the read succeeded.",
          "QUARTZ-OTTER-731",
          "Still QUARTZ-OTTER-731",
        ],
      ) do |_, _, prompts, options|
        reply =
          preserving_playground.reply_to(third_post, stream_reply: false, auto_set_title: false)
        checkpoint = reply.post_custom_prompt.custom_prompt.first
        expect(checkpoint[6]).to include(
          "version" => DiscourseAi::Completions::HistorySnapshot::VERSION,
          "source_id" => third_post.id,
          "user_id" => user.id,
        )
        followup = Fabricate(:post, topic: pm, user: user, raw: "Repeat the codeword")
        preserving_playground.reply_to(followup, stream_reply: false, auto_set_title: false)

        expect(options.map { |option| option[:feature_name] }).to eq(
          %w[context_compression bot bot],
        )
        expect(prompts[1].tool_choice).to eq("discourse_category_list")
        expect(prompts.last.tool_choice).to be_nil
        expect(prompts.first.messages.last[:content]).to include(first_post.raw, large_result)
        expect(prompts.last.messages.map { |message| message[:content] }).to include(
          checkpoint[0],
          followup.raw,
        )
        expect(prompts.last.messages.map { |message| message[:content] }).not_to include(
          large_result,
        )
      end
    end

    it "drops unsummarizable history, then resumes from that checkpoint on the next turn" do
      first_post.update!(raw: "Remember QUARTZ-OTTER-731")
      large_result = "Record: amber inventory checked. " * 4000
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          %w[{"arguments":{}} read tool_call read],
          [large_result, "read", "tool", "read"],
          ["DATA READ", bot_user.username],
        ],
      )
      claude_2.update!(max_prompt_tokens: 16_000)
      agent_record =
        Fabricate(:ai_agent, max_turn_tokens: 4000, compression_threshold: 50, tools: [])
      dropping_playground =
        described_class.new(
          DiscourseAi::Agents::Bot.as(
            bot_user,
            agent: agent_record.class_instance.new,
            model: claude_2,
          ),
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["", "Answer without the old read", "Follow-up answer"],
      ) do |_, _, prompts, options|
        reply = dropping_playground.reply_to(third_post, stream_reply: false, auto_set_title: false)

        expect(reply.raw).to eq("Answer without the old read")
        checkpoint = reply.post_custom_prompt.custom_prompt.first
        expect(checkpoint[0]).to include(
          DiscourseAi::Completions::ContextPreparation::HISTORY_DROPPED_NOTICE,
        )
        expect(checkpoint[6]).to include("source_id" => third_post.id)

        followup = Fabricate(:post, topic: pm, user: user, raw: "Repeat the codeword")
        dropping_playground.reply_to(followup, stream_reply: false, auto_set_title: false)

        expect(options.map { |option| option[:feature_name] }).to eq(
          %w[context_compression bot bot],
        )
        [prompts[1], prompts.last].each do |prompt|
          contents = prompt.messages.map { |message| message[:content].to_s }
          expect(contents).to include(checkpoint[0])
          expect(contents.join).not_to include(large_result)
        end
        expect(prompts.last.messages.map { |message| message[:content] }).to include(followup.raw)
      end
    end

    it "persists a partially retained earlier turn once across the next turn" do
      large_result = "Record: amber inventory checked. " * 4000
      PostCustomPrompt.create!(
        post_id: second_post.id,
        custom_prompt: [
          %w[{"arguments":{}} read tool_call read],
          [large_result, "read", "tool", "read"],
          ["DATA READ", bot_user.username],
        ],
      )
      third_post.update!(raw: "Also remember AMBER-FOX-42")
      recent_reply = Fabricate(:post, topic: pm, user: bot_user, raw: "Noted")
      PostCustomPrompt.create!(
        post_id: recent_reply.id,
        custom_prompt: [
          %w[{"arguments":{}} recent tool_call read],
          ["AMBER-FOX-42 stored", "recent", "tool", "read"],
          ["Noted", bot_user.username],
        ],
      )
      question = Fabricate(:post, topic: pm, user: user, raw: "Which codeword is stored?")
      claude_2.update!(max_prompt_tokens: 16_000)
      agent_record =
        Fabricate(:ai_agent, max_turn_tokens: 4000, compression_threshold: 50, tools: [])
      dropping_playground =
        described_class.new(
          DiscourseAi::Agents::Bot.as(
            bot_user,
            agent: agent_record.class_instance.new,
            model: claude_2,
          ),
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["", "AMBER-FOX-42", "Still AMBER-FOX-42"],
      ) do |_, _, prompts, options|
        dropping_playground.reply_to(question, stream_reply: false, auto_set_title: false)
        followup = Fabricate(:post, topic: pm, user: user, raw: "Repeat it")
        dropping_playground.reply_to(followup, stream_reply: false, auto_set_title: false)

        expect(options.map { |option| option[:feature_name] }).to eq(
          %w[context_compression bot bot],
        )
        [prompts[1], prompts.last].each do |prompt|
          transcript = prompt.messages.to_s
          expect(transcript).to include(
            DiscourseAi::Completions::ContextPreparation::HISTORY_DROPPED_NOTICE,
          )
          expect(transcript.scan(third_post.raw).size).to eq(1)
          expect(transcript.scan("AMBER-FOX-42 stored").size).to eq(1)
          expect(transcript).not_to include(large_result)
        end
        expect(prompts.last.messages.to_s).to include(question.raw, followup.raw)
      end
    end
  end

  describe "#title_playground with a multipart model response" do
    it "updates the topic title when the LLM returns multiple text blocks" do
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [["A concise ", "conversation title"]],
      ) { playground.title_playground(second_post, user) }

      expect(pm.reload.title).to eq("A concise conversation title")
    end
  end

  describe "is_bot_user_id?" do
    it "properly detects ALL bots as bot users" do
      agent = Fabricate(:ai_agent, enabled: false)
      agent.create_user!

      expect(DiscourseAi::AiBot::Playground.is_bot_user_id?(agent.user_id)).to eq(true)
    end
  end

  describe "custom tool integration" do
    fab!(:custom_tool) do
      AiTool.create!(
        name: "search",
        tool_name: "search",
        summary: "searching for things",
        description: "A test custom tool",
        parameters: [{ name: "query", type: "string", description: "Input for the custom tool" }],
        script:
          "function invoke(params) { return 'Custom tool result: ' + params.query; }; function details() { return 'did stuff'; }",
        created_by: user,
      )
    end

    fab!(:ai_agent) { Fabricate(:ai_agent, tools: ["custom-#{custom_tool.id}"]) }
    let(:tool_call) do
      DiscourseAi::Completions::ToolCall.new(
        name: "search",
        id: "666",
        parameters: {
          query: "Can you use the custom tool",
        },
      )
    end

    let(:bot) do
      DiscourseAi::Agents::Bot.as(bot_user, agent: ai_agent.class_instance.new, model: claude_2)
    end

    let(:playground) { DiscourseAi::AiBot::Playground.new(bot) }

    it "can create uploads from a tool" do
      custom_tool.update!(script: <<~JS)
        let imageBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/wcAAgEB/awxUE0AAAAASUVORK5CYII="
        function invoke(params) {
          let image = upload.create("image.png", imageBase64);
          chain.setCustomRaw(`![image](${image.short_url})`);
          return image.id;
        };
      JS

      tool_name = "custom-#{custom_tool.id}"
      ai_agent.update!(tools: [[tool_name, nil, true]], show_thinking: false)

      reply_post = nil
      prompts = nil

      responses = [tool_call]
      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |_, _, _prompts|
        new_post = Fabricate(:post, raw: "Can you use the custom tool?")
        reply_post = playground.reply_to(new_post)
        prompts = _prompts
      end

      expect(prompts.length).to eq(1)
      upload_id = prompts[0].messages[3][:content].to_i

      upload = Upload.find(upload_id)

      expect(reply_post.raw).to eq("![image](#{upload.short_url})")
    end

    it "can force usage of a tool" do
      tool_name = "custom-#{custom_tool.id}"
      ai_agent.update!(tools: [[tool_name, nil, true]], forced_tool_count: 1)
      responses = [tool_call, ["custom tool did stuff (maybe)"], ["new PM title"]]

      prompts = nil
      reply_post = nil

      private_message = Fabricate(:private_message_topic, user: user)

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |_, _, _prompts|
        new_post =
          Fabricate(:post, user: user, raw: "Can you use the custom tool?", topic: private_message)
        reply_post = playground.reply_to(new_post)
        prompts = _prompts
      end

      expect(prompts.length).to eq(3)
      expect(prompts[0].tool_choice).to eq("search")
      expect(prompts[1].tool_choice).to eq(nil)

      ai_agent.update!(forced_tool_count: 1)
      responses = ["no tool call here"]

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |_, _, _prompts|
        new_post =
          Fabricate(
            :post,
            user: user,
            raw: "Will you use the custom tool?",
            topic: reply_post.topic,
          )
        _reply_post = playground.reply_to(new_post)
        prompts = _prompts
      end

      expect(prompts.length).to eq(1)
      expect(prompts[0].tool_choice).to eq(nil)
    end

    it "separates consecutive thinking messages" do
      ai_agent.update!(show_thinking: true)
      agent_klass = AiAgent.all_agents.find { |agent_class| agent_class.name == ai_agent.name }
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent_klass.new, model: claude_2)
      playground = described_class.new(bot)
      responses = [
        [
          DiscourseAi::Completions::Thinking.new(message: "Web search: Anthropic AI news 2026"),
          DiscourseAi::Completions::Thinking.new(message: "Web search: OpenAI AI news 2026"),
          "Done",
        ],
      ]

      reply_post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        new_post = Fabricate(:post, raw: "Search AI news")
        reply_post = playground.reply_to(new_post)
      end

      expect(reply_post.raw).to include(
        "Web search: Anthropic AI news 2026\n\nWeb search: OpenAI AI news 2026",
      )
      thinking = PostCustomPrompt.find_by(post_id: reply_post.id).custom_prompt.first[4]
      expect(thinking["message"]).to eq(
        "Web search: Anthropic AI news 2026\n\nWeb search: OpenAI AI news 2026",
      )
    end

    it "closes a fenced thinking block before rendering visible content" do
      ai_agent.update!(show_thinking: true)
      agent_klass = AiAgent.all_agents.find { |agent_class| agent_class.name == ai_agent.name }
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent_klass.new, model: claude_2)
      playground = described_class.new(bot)
      responses = [
        [
          DiscourseAi::Completions::Thinking.new(
            message: "Code execution:\n\n```python\nprint(42)\n```",
          ),
          "![image](https://example.com/image.png)",
        ],
      ]

      reply_post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        new_post = Fabricate(:post, raw: "Render a chart")
        reply_post = playground.reply_to(new_post)
      end

      expect(reply_post.raw).to include(
        "```python\nprint(42)\n```\n</details>\n\n![image](https://example.com/image.png)",
      )
      expect(reply_post.cooked).to include(
        "</code></pre>\n</details>\n<p><img src=\"https://example.com/image.png\"",
      )
    end

    it "keeps trailing thinking outside the response text" do
      ai_agent.update!(show_thinking: true)
      agent_klass = AiAgent.all_agents.find { |agent_class| agent_class.name == ai_agent.name }
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent_klass.new, model: claude_2)
      playground = described_class.new(bot)
      responses = [
        ["Done", DiscourseAi::Completions::Thinking.new(message: "Web search: OpenAI news")],
      ]

      reply_post = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        new_post = Fabricate(:post, raw: "Search AI news")
        reply_post = playground.reply_to(new_post)
      end

      expect(reply_post.raw).to include("Done\n\n<details")
      expect(reply_post.raw).to end_with("</details>")
      thinking = PostCustomPrompt.find_by(post_id: reply_post.id).custom_prompt.first[4]
      expect(thinking["message"]).to eq("Web search: OpenAI news")
    end

    shared_examples "reporting tool script errors to the model" do |custom_output:|
      it "returns script errors to the model #{custom_output ? "after #{custom_output}" : "without custom output"}" do
        custom_tool.update!(script: <<~JS)
          function invoke() {
            #{custom_output ? "chain.#{custom_output}('Partial output');" : ""}
            throw new Error("Category not found");
          }
        JS
        source = Fabricate(:private_message_post, user: user, recipient: bot_user)
        answer = "The category lookup failed because the category was not found."
        reply = nil

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [tool_call, answer],
        ) do |_, _, prompts|
          reply = playground.reply_to(source, auto_set_title: false)

          tool_result = prompts.last.messages.find { |message| message[:type] == :tool }
          expect(tool_result).to include(id: tool_call.id, name: tool_call.name)
          expect(JSON.parse(tool_result[:content])).to eq("error" => "Error: Category not found")
        end

        expect(reply.raw).to eq(answer)
        tool_result = reply.post_custom_prompt.custom_prompt.find { |entry| entry[2] == "tool" }
        expect(tool_result.take(4)).to eq(
          ['{"error":"Error: Category not found"}', tool_call.id, "tool", tool_call.name],
        )
      end
    end

    context "when a script error has no custom output" do
      include_examples "reporting tool script errors to the model", custom_output: nil
    end

    context "when a script error follows setCustomRaw" do
      include_examples "reporting tool script errors to the model", custom_output: "setCustomRaw"
    end

    context "when a script error follows streamCustomRaw" do
      include_examples "reporting tool script errors to the model", custom_output: "streamCustomRaw"
    end

    it "disposes the custom tool once the tool call finishes" do
      DiscourseAi::Agents::Tools::Custom.any_instance.expects(:dispose).once

      DiscourseAi::Completions::Llm.with_prepared_responses([tool_call, "done"]) do
        playground.reply_to(Fabricate(:post, raw: "Can you use the custom tool?"))
      end
    end

    it "uses custom tool in conversation" do
      ai_agent.update!(show_thinking: true)
      agent_klass = AiAgent.all_agents.find { |p| p.name == ai_agent.name }
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent_klass.new, model: claude_2)
      playground = described_class.new(bot)

      responses = [tool_call, "custom tool did stuff (maybe)"]

      reply_post = nil

      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
        new_post = Fabricate(:post, raw: "Can you use the custom tool?")
        reply_post = playground.reply_to(new_post)
      end

      expected = <<~TXT.strip
        <details class='ai-thinking'><summary>#{I18n.t("discourse_ai.ai_bot.thinking")}</summary>

        **searching for things**
        did stuff

        </details>

        custom tool did stuff (maybe)
      TXT
      expect(reply_post.raw).to eq(expected)

      custom_prompt = PostCustomPrompt.find_by(post_id: reply_post.id).custom_prompt
      expected_prompt = [
        [
          "{\"arguments\":{\"query\":\"Can you use the custom tool\"}}",
          "666",
          "tool_call",
          "search",
          nil,
          nil,
        ],
        ["\"Custom tool result: Can you use the custom tool\"", "666", "tool", "search"],
        ["custom tool did stuff (maybe)", bot_user.username],
      ]

      expect(
        custom_prompt.map.with_index { |entry, index| entry.take(expected_prompt[index].length) },
      ).to eq(expected_prompt)
      expect(custom_prompt.map { |entry| entry[7]["user_id"] }.uniq).to eq(
        [reply_post.topic.posts.first.user_id],
      )

      custom_tool.update!(enabled: false)
      # so we pick up new cache
      agent_klass = AiAgent.all_agents.find { |p| p.name == ai_agent.name }
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent_klass.new, model: claude_2)
      playground = DiscourseAi::AiBot::Playground.new(bot)

      responses = ["custom tool did stuff (maybe)", tool_call]

      # lets ensure tool does not run...
      DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |_, _, _prompt|
        new_post = Fabricate(:post, raw: "Can you use the custom tool?")
        reply_post = playground.reply_to(new_post)
      end

      expect(reply_post.raw.strip).to eq("custom tool did stuff (maybe)")
    end
  end

  describe "image support" do
    before do
      Jobs.run_immediately!
      SiteSetting.ai_bot_allowed_groups = "#{Group::AUTO_GROUPS[:trust_level_0]}"
    end

    fab!(:agent) do
      AiAgent.create!(
        name: "Test Agent",
        description: "A test agent",
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        enabled: true,
        system_prompt: "You are a helpful bot",
        vision_enabled: true,
        vision_max_pixels: 1_000,
        default_llm_id: opus_model.id,
        allow_topic_mentions: true,
      )
    end

    fab!(:upload)

    it "sends images to llm" do
      post = nil

      agent.create_user!

      image = "![image](upload://#{upload.base62_sha1}.jpg)"
      body = "Hey @#{agent.user.username}, can you help me with this image? #{image}"

      prompts = nil
      options = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["I understood image"],
      ) do |_, _, inner_prompts, inner_options|
        options = inner_options
        post = create_post(user: admin, title: "some new topic I created", raw: body)

        prompts = inner_prompts
      end

      expect(options[0][:feature_name]).to eq("bot")

      content = prompts[0].messages[1][:content]

      expect(content).to include({ upload_id: upload.id })

      expect(prompts[0].max_pixels).to eq(1000)

      post.topic.reload
      last_post = post.topic.posts.order(:post_number).last

      expect(last_post.raw).to eq("I understood image")
    end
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
            name: "discourse_read_topic",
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

      it "posts the queued chat approval even if the follow-up runs out of credits" do
        target = Fabricate(:user)
        agent.update!(tools: ["SuspendUser"], require_approval: true)
        call =
          DiscourseAi::Completions::ToolCall.new(
            name: "suspend_user",
            id: "suspend",
            parameters: {
              username: target.username,
              duration_days: 3,
              reason: "spam",
            },
          )
        error =
          LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation: nil)
        DiscourseAi::Completions::Llm.with_prepared_responses([call, error]) do
          ChatSDK::Message.create(channel_id: dm_channel.id, raw: "Suspend user", guardian:)
        end

        messages = Chat::Message.where(chat_channel: dm_channel)
        expect(messages.pluck(:message)).to include(
          I18n.t("discourse_ai.llm_credit_allocation.limit_exceeded_user", reset_time: ""),
        )
        approval = messages.where.not(blocks: nil).sole
        expect(approval.blocks.first["elements"].first["action_id"]).to eq(
          "ai_tool_approval::approve::#{ReviewableAiToolAction.sole.id}",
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
            name: "discourse_category_list",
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

  describe "#title_playground" do
    let(:expected_response) { "This is a suggested title" }

    before { SiteSetting.min_personal_message_post_length = 5 }

    it "updates the title using bot suggestions" do
      DiscourseAi::Completions::Llm.with_prepared_responses([expected_response]) do
        playground.title_playground(third_post, user)
        expect(pm.reload.title).to eq(expected_response)
      end
    end

    it "falls back to an excerpt of the first post when the model returns nothing" do
      DiscourseAi::Completions::Llm.with_prepared_responses([""]) do
        playground.title_playground(third_post, user)
      end

      expect(pm.reload.title).to eq(first_post.raw)
    end

    it "truncates a title the model returns too long to be valid" do
      long_title = "word " * 100

      DiscourseAi::Completions::Llm.with_prepared_responses([long_title]) do
        playground.title_playground(third_post, user)
      end

      expect(pm.reload.title.length).to be <= SiteSetting.max_topic_title_length
      expect(pm.reload.title.downcase).to start_with("word word")
    end

    it "does not announce a title that was not saved" do
      PostRevisor.any_instance.stubs(:revise!).returns(false)

      messages =
        MessageBus.track_publish("/discourse-ai/ai-bot/topic-titles") do
          DiscourseAi::Completions::Llm.with_prepared_responses([expected_response]) do
            playground.title_playground(third_post, user)
          end
        end

      expect(messages).to be_empty
      expect(pm.reload.title).to eq("This is my special PM")
    end

    it "logs and swallows errors instead of propagating them to the caller" do
      PostRevisor.any_instance.stubs(:revise!).raises(StandardError.new("boom"))
      Discourse.expects(:warn_exception).once

      DiscourseAi::Completions::Llm.with_prepared_responses([expected_response]) do
        expect { playground.title_playground(third_post, user) }.to_not raise_error
      end
    end

    context "when the bot user's daily edit allowance is exhausted" do
      fab!(:agent) { Fabricate(:ai_agent, enabled: false) }
      fab!(:agent_user) { agent.create_user! }

      let(:agent_playground) do
        described_class.new(
          DiscourseAi::Agents::Bot.as(agent_user, agent: agent.class_instance.new, model: claude_2),
        )
      end

      before do
        RateLimiter.enable
        SiteSetting.editing_grace_period = 0
        SiteSetting.max_edits_per_day = 1
        SiteSetting.tl4_additional_edits_per_day_multiplier = 1
      end

      it "still updates the title" do
        expect(agent_user.trust_level).to eq(TrustLevel[4])
        expect(agent_user.staff?).to eq(false)

        scratch_post = Fabricate(:post, user: agent_user)
        PostRevisor.new(scratch_post).revise!(agent_user, raw: "using up the daily allowance")

        DiscourseAi::Completions::Llm.with_prepared_responses([expected_response]) do
          agent_playground.title_playground(third_post, user)
        end

        expect(pm.reload.title).to eq(expected_response)
      end
    end
  end

  describe "#reply_to" do
    it "reads a restricted category as the requester in a PM with the selected agent" do
      group = Fabricate(:group)
      group.add(user)
      category = Fabricate(:private_category, group:)
      agent = Fabricate(:ai_agent, tools: [["ListCategories", { "read_private" => true }, false]])
      agent_bot =
        DiscourseAi::Agents::Bot.as(bot_user, agent: agent.class_instance.new, model: claude_2)
      call =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_category_list",
          parameters: {
          },
          id: "list",
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([[call], "Found it"]) do
        reply = described_class.new(agent_bot).reply_to(third_post, auto_set_title: false)
        entry = reply.post_custom_prompt.custom_prompt.find { |item| item[2] == "tool" }
        expect(entry.first).to include(category.name)
      end
    end

    it "preserves thinking context between replies and correctly renders" do
      thinking_progress =
        DiscourseAi::Completions::Thinking.new(message: "I should say hello", partial: true)
      anthropic_info = { anthropic: { signature: "thinking-signature-123" } }
      thinking =
        DiscourseAi::Completions::Thinking.new(
          message: "I should say hello",
          partial: false,
          provider_info: anthropic_info,
        )

      thinking_redacted =
        DiscourseAi::Completions::Thinking.new(
          message: nil,
          partial: false,
          provider_info: {
            anthropic: {
              redacted_signature: "thinking-redacted-signature-123",
            },
          },
        )

      first_responses = [[thinking_progress, thinking, thinking_redacted, "Hello Sam"]]

      DiscourseAi::Completions::Llm.with_prepared_responses(first_responses) do
        playground.reply_to(third_post)
      end

      new_post = third_post.topic.reload.posts.order(:post_number).last
      # confirm message is there
      expect(new_post.raw).to include("Hello Sam")
      # confirm thinking is there
      expect(new_post.raw).to include("I should say hello")

      post = Fabricate(:post, topic: third_post.topic, user: user, raw: "Say Cat")

      prompt_detail = nil
      # Capture the prompt to verify thinking context was included
      DiscourseAi::Completions::Llm.with_prepared_responses(["Cat"]) do |_, _, prompts|
        playground.reply_to(post)
        prompt_detail = prompts.first
      end

      last_messages = prompt_detail.messages.last(2)

      expect(last_messages).to eq(
        [
          {
            type: :model,
            content: "Hello Sam",
            thinking: "I should say hello",
            thinking_provider_info: {
              anthropic: {
                signature: "thinking-signature-123",
                redacted_signature: "thinking-redacted-signature-123",
              },
            },
          },
          { type: :user, content: "Say Cat", id: user.username },
        ],
      )
    end

    it "streams the bot reply through MB and create a new post in the PM with a cooked responses" do
      expected_bot_response =
        "Hello this is a bot and what you just said is an interesting question"

      DiscourseAi::Completions::Llm.with_prepared_responses([expected_bot_response]) do
        messages =
          MessageBus.track_publish("discourse-ai/ai-bot/topic/#{pm.id}") do
            playground.reply_to(third_post)
          end

        reply = pm.reload.posts.last

        noop_signal = messages.pop
        expect(noop_signal.data[:noop]).to eq(true)

        done_signal = messages.pop
        expect(done_signal.data[:done]).to eq(true)
        expect(done_signal.data[:cooked]).to eq(reply.cooked)

        expect(messages.first.data[:raw]).to eq("")

        expect(reply.cooked).to eq(PrettyText.cook(expected_bot_response))

        messages[1..-1].each do |m|
          expect(expected_bot_response.start_with?(m.data[:raw])).to eq(true)
        end
      end
    end

    it "only streams the reply to the PM's participants" do
      messages =
        DiscourseAi::Completions::Llm.with_prepared_responses(["the secret bot reply"]) do
          MessageBus.track_publish("discourse-ai/ai-bot/topic/#{pm.id}") do
            playground.reply_to(third_post)
          end
        end

      message = messages.first
      expect(message.user_ids).to contain_exactly(user.id, bot_user.id)
      expect(message.group_ids).to be_nil
    end

    it "streams the reply to a participant authorized through an allowed group" do
      group = Fabricate(:group)
      group_pm =
        Fabricate(
          :private_message_topic,
          user: user,
          topic_allowed_users: [
            Fabricate.build(:topic_allowed_user, user: user),
            Fabricate.build(:topic_allowed_user, user: bot_user),
          ],
          topic_allowed_groups: [Fabricate.build(:topic_allowed_group, group: group)],
        )
      Fabricate(:post, topic: group_pm, user: user, post_number: 1, raw: "group opening message")
      group_post =
        Fabricate(
          :post,
          topic: group_pm,
          user: user,
          post_number: 2,
          raw: "a private group question",
        )

      messages =
        DiscourseAi::Completions::Llm.with_prepared_responses(["a reply to the group"]) do
          MessageBus.track_publish("discourse-ai/ai-bot/topic/#{group_pm.id}") do
            playground.reply_to(group_post)
          end
        end

      message = messages.first
      expect(message.user_ids).to contain_exactly(user.id, bot_user.id)
      expect(message.group_ids).to contain_exactly(group.id)
    end

    it "stops streaming to participants removed while generating" do
      removed = Fabricate(:user)
      pm.topic_allowed_users.create!(user: removed)

      DiscourseAi::AiBot::PostStreamer.on_callback =
        lambda do |callback|
          pm.topic_allowed_users.where(user: removed).destroy_all
          callback.call
        end

      messages =
        DiscourseAi::Completions::Llm.with_prepared_responses([%w[the secret bot reply]]) do
          MessageBus.track_publish("discourse-ai/ai-bot/topic/#{pm.id}") do
            playground.reply_to(third_post)
          end
        end

      expect(messages.first.user_ids).to include(removed.id)
      expect(messages.last.data[:noop]).to eq(true)
      expect(messages.last.user_ids).not_to include(removed.id)
    ensure
      DiscourseAi::AiBot::PostStreamer.on_callback = nil
    end

    it "stops streaming once the PM is deleted while generating" do
      DiscourseAi::AiBot::PostStreamer.on_callback =
        lambda do |callback|
          pm.trash!
          callback.call
        end

      messages =
        DiscourseAi::Completions::Llm.with_prepared_responses([%w[the secret bot reply]]) do
          MessageBus.track_publish("discourse-ai/ai-bot/topic/#{pm.id}") do
            playground.reply_to(third_post)
          end
        end

      expect(messages.map { |m| m.data[:raw] }).to eq([""])
    ensure
      DiscourseAi::AiBot::PostStreamer.on_callback = nil
    end

    it "supports multiple function calls" do
      tool_call1 =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_search",
          id: "search",
          parameters: {
            search_query: "testing various things",
          },
        )

      tool_call2 =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_search",
          id: "search",
          parameters: {
            search_query: "another search",
          },
        )

      response2 = "I found stuff"

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [[tool_call1, tool_call2], response2],
      ) { playground.reply_to(third_post) }

      last_post = third_post.topic.reload.posts.order(:post_number).last

      expect(last_post.raw).to include("testing various things")
      expect(last_post.raw).to include("another search")
      expect(last_post.raw).to include("I found stuff")
    end

    it "supports disabling thinking" do
      agent = Fabricate(:ai_agent, show_thinking: false, tools: ["Search"])
      bot = DiscourseAi::Agents::Bot.as(bot_user, agent: agent.class_instance.new, model: claude_2)
      playground = described_class.new(bot)

      response1 =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_search",
          id: "search",
          parameters: {
            search_query: "testing various things",
          },
        )

      response2 = "I found stuff"

      DiscourseAi::Completions::Llm.with_prepared_responses([response1, response2]) do
        playground.reply_to(third_post)
      end

      last_post = third_post.topic.reload.posts.order(:post_number).last

      expect(last_post.raw).to eq("I found stuff")
    end

    it "does not include placeholders in conversation context but includes all completions" do
      response1 =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_search",
          id: "search",
          parameters: {
            search_query: "testing various things",
          },
        )

      response2 = "I found some really amazing stuff!"

      DiscourseAi::Completions::Llm.with_prepared_responses([response1, response2]) do
        playground.reply_to(third_post)
      end

      last_post = third_post.topic.reload.posts.order(:post_number).last
      custom_prompt = PostCustomPrompt.where(post_id: last_post.id).first.custom_prompt

      expect(custom_prompt.length).to eq(3)
      expect(custom_prompt.to_s).not_to include("<details>")
      expect(custom_prompt.last.first).to eq(response2)
      expect(custom_prompt.last[1]).to eq(bot_user.username)
    end

    it "sends credit limit error message when credit limit is exceeded in PM" do
      seeded_llm = Fabricate(:seeded_model)
      allocation =
        Fabricate(
          :llm_credit_allocation,
          llm_model: seeded_llm,
          daily_credits: 1000,
          daily_used: 1000,
        )

      exception = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)
      allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(exception)

      expect { playground.reply_to(third_post) }.not_to raise_error

      last_post = pm.reload.posts.order(:post_number).last

      expected_message =
        I18n.t(
          "discourse_ai.llm_credit_allocation.limit_exceeded_user",
          reset_time: allocation.formatted_reset_time,
        )
      expect(last_post.raw).to include(expected_message)
      expect(last_post.user_id).to eq(bot_user.id)
    end

    it "does not send a credit limit error message in silent mode" do
      seeded_llm = Fabricate(:seeded_model)
      allocation =
        Fabricate(
          :llm_credit_allocation,
          llm_model: seeded_llm,
          daily_credits: 1000,
          daily_used: 1000,
        )

      exception = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)
      allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(exception)

      expect { playground.reply_to(third_post, silent_mode: true) }.not_to raise_error

      expect(pm.reload.posts.count).to eq(3)
      expect(pm.posts.order(:post_number).last.id).to eq(third_post.id)
    end

    it "sends admin credit limit error message when credit limit is exceeded for admin users" do
      seeded_llm = Fabricate(:seeded_model)
      allocation =
        Fabricate(
          :llm_credit_allocation,
          llm_model: seeded_llm,
          daily_credits: 1000,
          daily_used: 1000,
        )

      # Add admin to existing PM
      pm.topic_allowed_users.create!(user_id: admin.id)

      admin_post =
        Fabricate(:post, topic: pm, user: admin, post_number: 4, raw: "Hello bot from admin")

      exception = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:)
      allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(exception)

      expect { playground.reply_to(admin_post) }.not_to raise_error

      last_post = pm.reload.posts.order(:post_number).last

      expected_message =
        I18n.t(
          "discourse_ai.llm_credit_allocation.limit_exceeded_admin",
          reset_time: allocation.formatted_reset_time,
        )
      expect(last_post.raw).to include(expected_message)
      expect(last_post.user_id).to eq(bot_user.id)
    end

    context "when whispering in a public topic" do
      fab!(:topic_post) { Fabricate(:post, user: user) }

      def last_reply
        topic_post.topic.reload.posts.order(:post_number).last
      end

      it "whispers the credit limit error" do
        allocation =
          Fabricate(
            :llm_credit_allocation,
            llm_model: Fabricate(:seeded_model),
            daily_credits: 1000,
            daily_used: 1000,
          )
        allow(LlmCreditAllocation).to receive(:check_credits!).and_raise(
          LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation:),
        )

        playground.reply_to(topic_post, whisper: true)

        expect(last_reply.raw).to include(
          I18n.t(
            "discourse_ai.llm_credit_allocation.limit_exceeded_user",
            reset_time: allocation.formatted_reset_time,
          ),
        )
        expect(last_reply).to be_whisper
      end

      it "tells tools the reply is a whisper" do
        expect_any_instance_of(DiscourseAi::Agents::BotContext).to receive(:whisper_reply=).with(
          true,
        ).and_call_original

        DiscourseAi::Completions::Llm.with_prepared_responses(["Triage done"]) do
          playground.reply_to(topic_post, whisper: true)
        end
      end

      it "whispers the reply when the history changes while replying" do
        DiscourseAi::Completions::Llm.with_prepared_responses(["Triage done"]) do
          playground.reply_to(topic_post, whisper: true) do
            topic_post.update_columns(raw: "Edited while replying")
          end
        end

        expect(last_reply.raw).to include("Triage done", "history_changed")
        expect(last_reply).to be_whisper
      end

      it "whispers the reply when an unexpected error interrupts it" do
        allow_any_instance_of(DiscourseAi::Completions::HistorySnapshot).to receive(
          :stamp!,
        ).and_raise(StandardError, "boom")

        DiscourseAi::Completions::Llm.with_prepared_responses(["Triage done"]) do
          expect { playground.reply_to(topic_post, whisper: true) }.to raise_error(
            StandardError,
            "boom",
          )
        end

        expect(last_reply.raw).to include("Triage done", "boom")
        expect(last_reply).to be_whisper
      end
    end
  end

  describe "#canceling a completions" do
    after { DiscourseAi::AiBot::PostStreamer.on_callback = nil }

    it "preserves the old answer if a retry is cancelled during thinking" do
      original = "Answer before retry"
      reply =
        DiscourseAi::Completions::Llm.with_prepared_responses([original]) do
          playground.reply_to(third_post)
        end
      cancel_manager = DiscourseAi::Completions::CancelManager.new
      DiscourseAi::AiBot::PostStreamer.on_callback = ->(_callback) { cancel_manager.cancel! }
      thinking = DiscourseAi::Completions::Thinking.new(message: "Considering the question")
      DiscourseAi::Completions::Llm.with_prepared_responses([thinking]) do
        playground.reply_to(third_post, existing_reply_post: reply, cancel_manager: cancel_manager)
      end
      expect(cancel_manager).to be_cancelled
      expect(reply.reload.raw).to eq(original)
    end

    it "cancels a completion halfway through" do
      body = <<~STRING.strip
      event: message_start
      data: {"type": "message_start", "message": {"id": "msg_1nZdL29xx5MUA1yADyHTEsnR8uuvGzszyY", "type": "message", "role": "assistant", "content": [], "model": "claude-3-opus-20240229", "stop_reason": null, "stop_sequence": null, "usage": {"input_tokens": 25, "output_tokens": 1}}}

      event: content_block_start
      data: {"type": "content_block_start", "index":0, "content_block": {"type": "text", "text": ""}}

      event: ping
      data: {"type": "ping"}

      |event: content_block_delta
      data: {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "Hello"}}

      |event: content_block_delta
      data: {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "1"}}

      |event: content_block_delta
      data: {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "2"}}

      |event: content_block_delta
      data: {"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": "3"}}

      event: content_block_stop
      data: {"type": "content_block_stop", "index": 0}

      event: message_delta
      data: {"type": "message_delta", "delta": {"stop_reason": "end_turn", "stop_sequence":null, "usage":{"output_tokens": 15}}}

      event: message_stop
      data: {"type": "message_stop"}
    STRING

      split = body.split("|")

      cancel_manager = DiscourseAi::Completions::CancelManager.new

      count = 0
      DiscourseAi::AiBot::PostStreamer.on_callback =
        proc do |callback|
          count += 1
          cancel_manager.cancel! if count == 2
          raise "this should not happen" if count > 2
        end

      require_relative("../../completions/endpoints/endpoint_compliance")
      EndpointMock.with_chunk_array_support do
        stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(
          status: 200,
          body: split,
        )
        # we are going to need to use real data here cause we want to trigger the
        # base endpoint to cancel part way through
        playground.reply_to(third_post, cancel_manager: cancel_manager)
      end

      last_post = third_post.topic.posts.order(:id).last

      # not Hello123, we cancelled at 1
      expect(last_post.raw).to eq("Hello1")
    end
  end

  describe "#available_bot_usernames" do
    it "includes agent users" do
      agent = Fabricate(:ai_agent)
      agent.create_user!

      expect(playground.available_bot_usernames).to include(agent.user.username)
    end
  end

  describe "custom tool context injection" do
    let!(:custom_tool) do
      AiTool.create!(
        name: "context_tool",
        tool_name: "context_tool",
        summary: "tool with custom context",
        description: "A test custom tool that injects context",
        parameters: [{ name: "query", type: "string", description: "Input for the custom tool" }],
        script: <<~JS,
          function invoke(params) {
            return 'Custom tool result: ' + params.query;
          }

          function customContext() {
            return "This is additional context from the tool";
          }

          function details() {
            return 'executed with custom context';
          }
        JS
        created_by: user,
      )
    end

    let!(:ai_agent) { Fabricate(:ai_agent, tools: ["custom-#{custom_tool.id}"]) }
    let(:bot) do
      DiscourseAi::Agents::Bot.as(bot_user, agent: ai_agent.class_instance.new, model: claude_2)
    end
    let(:playground) { DiscourseAi::AiBot::Playground.new(bot) }

    it "injects custom context into the prompt" do
      prompts = nil
      response = "I received the additional context"

      DiscourseAi::Completions::Llm.with_prepared_responses([response]) do |_, _, _prompts|
        new_post = Fabricate(:post, raw: "Can you use the custom context tool?")
        playground.reply_to(new_post)
        prompts = _prompts
      end

      # The first prompt should have the custom context prepended to the user message
      user_message = prompts[0].messages.last
      expect(user_message[:content]).to include("This is additional context from the tool")
      expect(user_message[:content]).to include("Can you use the custom context tool?")
    end
  end

  describe "oversized custom tool results" do
    let!(:custom_tool) do
      AiTool.create!(
        name: "dump_tool",
        tool_name: "dump_tool",
        summary: "returns a huge payload",
        description: "Returns far more text than any context window",
        parameters: [{ name: "label", type: "string", description: "Label" }],
        script: <<~JS,
          function invoke(params) {
            return params.label + " start " + "row of data ".repeat(40000) + params.label + " end";
          }
        JS
        created_by: user,
      )
    end

    let!(:ai_agent) { Fabricate(:ai_agent, tools: ["custom-#{custom_tool.id}"]) }

    it "caps a parallel batch in the prompt and in the stored reply context" do
      claude_2.update!(max_prompt_tokens: 16_000, max_output_tokens: 2000)
      bot =
        DiscourseAi::Agents::Bot.as(bot_user, agent: ai_agent.class_instance.new, model: claude_2)
      calls =
        %w[first second].map do |label|
          DiscourseAi::Completions::ToolCall.new(
            name: "dump_tool",
            parameters: {
              label: label,
            },
            id: "dump-#{label}",
          )
        end
      post = Fabricate(:post, raw: "Dump everything")

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [calls, "Both dumps reviewed"],
      ) do |_, _, prompts|
        DiscourseAi::AiBot::Playground.new(bot).reply_to(post, auto_set_title: false)

        results = prompts.last.messages.select { |message| message[:type] == :tool }
        expect(results.pluck(:id)).to eq(%w[dump-first dump-second])
        expect(results.pluck(:content)).to all(include("characters omitted"))
        expect(results.first[:content]).to include("first start").and(include("first end"))
        sizes = results.map { |message| claude_2.tokenizer_class.size(message[:content]) }
        probe = DiscourseAi::Completions::Prompt.new(messages: [{ type: :user, content: "." }])
        input_budget = claude_2.to_llm.prompt_capacity(probe)[1]
        expect(sizes.sum).to be <=
          input_budget * DiscourseAi::Completions::ToolResultGuard::BATCH_SHARE
      end

      reply = post.topic.posts.order(:post_number).last
      stored = reply.post_custom_prompt.custom_prompt.select { |entry| entry[2] == "tool" }
      expect(stored.map(&:first)).to all(include("characters omitted"))
    end
  end

  describe "custom tool system message injection" do
    let!(:custom_tool) do
      AiTool.create!(
        name: "system_msg_tool",
        tool_name: "system_msg_tool",
        summary: "tool with custom system message",
        description: "A test custom tool that injects into system prompt",
        parameters: [{ name: "query", type: "string", description: "Input" }],
        script: <<~JS,
          function invoke(params) {
            return 'Tool result: ' + params.query;
          }

          function customSystemMessage() {
            return "You must always respond in haiku format.";
          }
        JS
        created_by: user,
      )
    end

    let!(:ai_agent) { Fabricate(:ai_agent, tools: ["custom-#{custom_tool.id}"]) }
    let(:bot) do
      DiscourseAi::Agents::Bot.as(bot_user, agent: ai_agent.class_instance.new, model: claude_2)
    end
    let(:playground) { DiscourseAi::AiBot::Playground.new(bot) }

    it "injects custom system message into the system prompt" do
      prompts = nil
      response = "I received the system instructions"

      DiscourseAi::Completions::Llm.with_prepared_responses([response]) do |_, _, _prompts|
        new_post = Fabricate(:post, raw: "Hello bot")
        playground.reply_to(new_post)
        prompts = _prompts
      end

      system_message = prompts[0].messages.first
      expect(system_message[:type]).to eq(:system)
      expect(system_message[:content]).to include("You must always respond in haiku format.")
    end
  end

  describe "custom tool with both context and system message hooks" do
    let!(:custom_tool) do
      AiTool.create!(
        name: "dual_hook_tool",
        tool_name: "dual_hook_tool",
        summary: "tool with both hooks",
        description: "A test custom tool with both customContext and customSystemMessage",
        parameters: [{ name: "query", type: "string", description: "Input" }],
        script: <<~JS,
          function invoke(params) {
            return 'result';
          }

          function customContext() {
            return "Context from the tool";
          }

          function customSystemMessage() {
            return "System instructions from the tool";
          }
        JS
        created_by: user,
      )
    end

    let!(:ai_agent) { Fabricate(:ai_agent, tools: ["custom-#{custom_tool.id}"]) }
    let(:bot) do
      DiscourseAi::Agents::Bot.as(bot_user, agent: ai_agent.class_instance.new, model: claude_2)
    end
    let(:playground) { DiscourseAi::AiBot::Playground.new(bot) }

    it "injects both hooks into the correct prompt locations" do
      prompts = nil
      response = "I received both injections"

      DiscourseAi::Completions::Llm.with_prepared_responses([response]) do |_, _, _prompts|
        new_post = Fabricate(:post, raw: "Hello bot")
        playground.reply_to(new_post)
        prompts = _prompts
      end

      system_message = prompts[0].messages.first
      expect(system_message[:type]).to eq(:system)
      expect(system_message[:content]).to include("System instructions from the tool")

      user_message = prompts[0].messages.last
      expect(user_message[:content]).to include("Context from the tool")
      expect(user_message[:content]).to include("Hello bot")
    end
  end

  it "does not raise 'can't modify frozen attributes' when retrying a reply with thinking" do
    thinking_progress =
      DiscourseAi::Completions::Thinking.new(message: "I should say hello", partial: true)
    anthropic_info = { anthropic: { signature: "thinking-signature-123" } }
    thinking =
      DiscourseAi::Completions::Thinking.new(
        message: "I should say hello",
        partial: false,
        provider_info: anthropic_info,
      )

    # 1. First reply that creates thinking context
    first_responses = [[thinking_progress, thinking, "Hello Sam"]]

    reply_post = nil
    DiscourseAi::Completions::Llm.with_prepared_responses(first_responses) do
      reply_post = playground.reply_to(third_post)
    end

    expect(PostCustomPrompt.exists?(post_id: reply_post.id)).to eq(true)

    # 2. Retry the same reply (this is what triggers the bug)
    second_responses = [[thinking_progress, thinking, "Hello again Sam"]]

    expect {
      DiscourseAi::Completions::Llm.with_prepared_responses(second_responses) do
        playground.reply_to(third_post, existing_reply_post: reply_post)
      end
    }.not_to raise_error
  end

  describe ".legacy_recipient_for" do
    it "rejects an ambiguous conversation when the preferred bot is no longer a participant" do
      first_model_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      second_model_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      former_model_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, first_model_user.id)
      opus_model.update_column(:user_id, second_model_user.id)
      Fabricate(:llm_model).update_column(:user_id, former_model_user.id)
      topic = Fabricate(:private_message_topic, user:, recipient: first_model_user)
      topic.topic_allowed_users.create!(user: second_model_user)
      topic.custom_fields[described_class::BOT_USER_PREF_ID_CUSTOM_FIELD] = former_model_user.id
      topic.save_custom_fields

      expect { described_class.legacy_recipient_for(topic, []) }.to raise_error(
        DiscourseAi::AiBot::ConversationRoute::Error,
        I18n.t("discourse_ai.ai_bot.errors.ambiguous_model"),
      )
    end

    it "continues a legacy conversation with its preferred model recipient" do
      first_model_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      preferred_model_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      claude_2.update_column(:user_id, first_model_user.id)
      opus_model.update_column(:user_id, preferred_model_user.id)
      toggle_enabled_bots(bots: [claude_2, opus_model])
      SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      general_agent.update!(allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]])
      topic = Fabricate(:private_message_topic, user:, recipient: first_model_user)
      topic.topic_allowed_users.create!(user: preferred_model_user)
      topic.custom_fields[described_class::BOT_USER_PREF_ID_CUSTOM_FIELD] = preferred_model_user.id
      topic.custom_fields["ai_agent"] = general_agent.name
      topic.save_custom_fields
      post = Fabricate(:post, topic:, user:)

      expect_enqueued_with(
        job: :create_ai_reply,
        args: {
          post_id: post.id,
          agent_id: general_agent.id,
          llm_model_id: opus_model.id,
        },
      ) { described_class.schedule_reply(post) }
    end

    it "rejects a private message with multiple eligible agent recipients" do
      second_agent =
        Fabricate(
          :ai_agent,
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          allow_personal_messages: true,
          default_llm: claude_2,
        ).tap(&:ensure_user!)
      topic = Fabricate(:private_message_topic, user:, recipient: general_agent.user)
      topic.topic_allowed_users.create!(user: second_agent.user)
      mentionables = [{ user_id: general_agent.user_id }, { user_id: second_agent.user_id }]

      expect { described_class.legacy_recipient_for(topic, mentionables) }.to raise_error(
        DiscourseAi::AiBot::ConversationRoute::Error,
        I18n.t("discourse_ai.ai_bot.errors.ambiguous_agent"),
      )
    end
  end

  describe ".reply_to_post" do
    it "uses the automation agent model instead of the conversation model" do
      post = Fabricate(:post, user:)
      post.topic.custom_fields[DiscourseAi::AiBot::TOPIC_AI_LLM_MODEL_ID_FIELD] = opus_model.id
      post.topic.save_custom_fields

      DiscourseAi::Completions::Llm.with_prepared_responses(["Automation response"]) do
        described_class.reply_to_post(
          post:,
          agent_id: general_agent.id,
          attributed_user: Discourse.system_user,
        )
      end

      reply = post.topic.posts.order(:post_number).last
      expect(reply.raw).to eq("Automation response")
      expect(reply.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "uses the automation agent model instead of a previous reply model" do
      post = Fabricate(:post, user:)
      Fabricate(
        :post,
        topic: post.topic,
        user: bot_user,
        custom_fields: {
          DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD => opus_model.id,
        },
      )

      DiscourseAi::Completions::Llm.with_prepared_responses(["Automation response"]) do
        described_class.reply_to_post(
          post:,
          agent_id: general_agent.id,
          attributed_user: Discourse.system_user,
        )
      end

      reply = post.topic.posts.order(:post_number).last
      expect(reply.raw).to eq("Automation response")
      expect(reply.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "replies as the given user when the agent has no user" do
      post = Fabricate(:post, user: user)
      speaker = Fabricate(:user)
      agent_without_user = Fabricate(:ai_agent, default_llm: claude_2, user_id: nil)

      DiscourseAi::Completions::Llm.with_prepared_responses(["Reply from override"]) do
        described_class.reply_to_post(post:, user: speaker, agent_id: agent_without_user.id)
      end

      reply = post.topic.reload.posts.order(:post_number).last
      expect(reply.raw).to eq("Reply from override")
      expect(reply.user).to eq(speaker)
    end
  end

  describe "regenerated reply history" do
    it "replaces old evidence on plain, thinking and tool regeneration before the next turn" do
      %i[plain thinking tools].each do |kind|
        source =
          Fabricate(
            :private_message_post,
            user: user,
            recipient: bot_user,
            raw: "Please answer this request",
          )
        old_thinking = DiscourseAi::Completions::Thinking.new(message: "Obsolete private reasoning")
        reply = nil
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [[old_thinking, "Obsolete answer"]],
        ) { reply = playground.reply_to(source, auto_set_title: false) }
        responses =
          case kind
          when :plain
            ["Replacement answer"]
          when :thinking
            [
              [
                DiscourseAi::Completions::Thinking.new(message: "Replacement reasoning"),
                "Replacement answer",
              ],
            ]
          when :tools
            [
              DiscourseAi::Completions::ToolCall.new(
                name: "discourse_read_topic",
                parameters: {
                  topic_id: source.topic_id,
                  post_numbers: [1],
                },
                id: "replacement-read",
              ),
              "Replacement answer",
            ]
          end
        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
          playground.reply_to(source, existing_reply_post: reply, auto_set_title: false)
        end
        reply.reload
        expect(reply.raw).to include("Replacement answer")
        expect(reply.post_custom_prompt).to be_nil if kind == :plain
        latest = Fabricate(:post, topic: source.topic, user: user, raw: "What did you answer?")
        DiscourseAi::Completions::Llm.with_prepared_responses(["Next answer"]) do |_, _, prompts|
          playground.reply_to(latest, auto_set_title: false)
          expect(prompts.first.messages.to_s).to include("Replacement answer")
          expect(prompts.first.messages.to_s).not_to include(
            "Obsolete answer",
            old_thinking.message,
          )
        end
      end
    end

    it "retains old and new evidence on append, and preserves the old checkpoint after a failed regeneration" do
      source =
        Fabricate(
          :private_message_post,
          user: user,
          recipient: bot_user,
          raw: "Please answer this request",
        )
      thinking = DiscourseAi::Completions::Thinking.new(message: "Original reasoning")
      reply = nil
      DiscourseAi::Completions::Llm.with_prepared_responses([[thinking, "Original answer"]]) do
        reply = playground.reply_to(source, auto_set_title: false)
      end
      original_context = reply.post_custom_prompt.custom_prompt.deep_dup
      # The output reservation leaves no input capacity, so no compaction can help.
      claude_2.update!(max_prompt_tokens: 16_000, max_output_tokens: 16_000)
      source.update_columns(raw: "Regenerate this request")
      small_window_playground =
        described_class.new(
          DiscourseAi::Agents::Bot.as(bot_user, agent: bot.agent, model: claude_2),
        )
      DiscourseAi::Completions::Llm.with_prepared_responses(["unused"]) do
        small_window_playground.reply_to(source, existing_reply_post: reply, auto_set_title: false)
      end
      expect(reply.reload.post_custom_prompt.custom_prompt).to eq(original_context)
      expect(reply.raw).to include("Original answer")
      source.update!(raw: "Please extend the original answer")
      DiscourseAi::Completions::Llm.with_prepared_responses(["Appended answer"]) do
        playground.reply_to(
          source,
          existing_reply_post: reply,
          append_to_existing_reply: true,
          auto_set_title: false,
        )
      end
      latest = Fabricate(:post, topic: source.topic, user: user, raw: "What did you answer?")
      DiscourseAi::Completions::Llm.with_prepared_responses(["Next answer"]) do |_, _, prompts|
        playground.reply_to(latest, auto_set_title: false)
        expect(prompts.first.messages.to_s).to include(
          "Original answer",
          "Appended answer",
          thinking.message,
        )
      end
    end

    it "continues without duplicating the request when executed tool evidence cannot be summarized" do
      SiteSetting.max_post_length = 150_000
      claude_2.update!(max_prompt_tokens: 16_000)
      small_window_playground =
        described_class.new(
          DiscourseAi::Agents::Bot.as(bot_user, agent: bot.agent, model: claude_2),
        )
      source =
        Fabricate(
          :private_message_post,
          user: user,
          recipient: bot_user,
          raw: "requirement " * 10_000,
        )
      data = Fabricate(:post, raw: "Important tool evidence " * 5000)
      call =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_read_topic",
          parameters: {
            topic_id: data.topic_id,
            post_numbers: [1],
          },
          id: "executed-read",
        )
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [["Partial answer before the action", call], "", "Final answer"],
      ) { small_window_playground.reply_to(source, auto_set_title: false) }
      reply = source.topic.posts.order(:post_number).last
      expect(reply.raw).to include("Partial answer before the action", "Final answer")
      expect(reply.raw).not_to include("hard_overflow", "empty_summary")
      entries = reply.post_custom_prompt.custom_prompt
      tool_entry = entries.find { |entry| entry[2] == "tool" }
      expect(tool_entry[1]).to eq(call.id)
      expect(tool_entry[0]).to include("Important tool evidence")

      # A large window keeps the follow-up uncompacted, so a replayed copy would show.
      claude_2.update!(max_prompt_tokens: 200_000)
      follow_up = Fabricate(:post, topic: source.topic, user: user, raw: "Follow up")
      DiscourseAi::Completions::Llm.with_prepared_responses(
        Array.new(6, "Answer"),
      ) do |_, _, prompts|
        described_class.new(
          DiscourseAi::Agents::Bot.as(bot_user, agent: bot.agent, model: claude_2),
        ).reply_to(follow_up, auto_set_title: false)
        next_prompt = prompts.find { |prompt| prompt.messages.to_s.include?("Follow up") }
        requirements =
          next_prompt.messages.sum { |message| message[:content].to_s.scan("requirement").size }
        expect(requirements).to be <= 10_000
      end
    end

    it "preserves non-streamed tool evidence when maintenance hits a quota failure" do
      SiteSetting.max_post_length = 150_000
      claude_2.update!(max_prompt_tokens: 16_000)
      limited_playground =
        described_class.new(
          DiscourseAi::Agents::Bot.as(bot_user, agent: bot.agent, model: claude_2),
        )
      source =
        Fabricate(
          :private_message_post,
          user: user,
          recipient: bot_user,
          raw: "requirement " * 10_000,
        )
      data = Fabricate(:post, raw: "Important tool evidence " * 5000)
      call =
        DiscourseAi::Completions::ToolCall.new(
          name: "discourse_read_topic",
          parameters: {
            topic_id: data.topic_id,
            post_numbers: [1],
          },
          id: "quota-read",
        )
      quota_error = LlmQuotaUsage::QuotaExceededError.new("Quota exhausted")
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [["Partial answer before the action", call], quota_error],
      ) do
        expect {
          limited_playground.reply_to(source, stream_reply: false, auto_set_title: false)
        }.to raise_error(LlmQuotaUsage::QuotaExceededError)
      end
      reply = source.topic.posts.order(:post_number).last
      expect(reply.raw).to include("Partial answer before the action", quota_error.message)
      expect(reply.post_custom_prompt.custom_prompt.find { |entry| entry[2] == "tool" }[1]).to eq(
        call.id,
      )
    end

    it "stops cancellation normally while retaining the partial answer" do
      cancel_manager = DiscourseAi::Completions::CancelManager.new
      reply = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(["Partial answer"]) do
        reply =
          playground.reply_to(third_post, cancel_manager: cancel_manager, auto_set_title: false) do
            cancel_manager.cancel!
          end
      end
      expect(reply.raw).to eq("Partial answer")
      expect(reply.raw).not_to include("cancelled", "prepare this conversation")
    end
  end

  describe "retrying a reply in a public topic" do
    fab!(:public_topic, :topic)
    fab!(:prompt_post) do
      Fabricate(:post, topic: public_topic, user: user, raw: "Hello bot, can you help me?")
    end
    fab!(:bot_reply) do
      Fabricate(:post, topic: public_topic, user: bot_user, raw: "This is the first answer")
    end

    it "posts only the credit error when an approval continuation runs out of credits" do
      error = LlmCreditAllocation::CreditLimitExceeded.new("Credit limit exceeded", allocation: nil)
      DiscourseAi::Completions::Llm.with_prepared_responses([error]) do
        playground.reply_to(
          prompt_post,
          existing_reply_post: bot_reply,
          append_to_existing_reply: true,
        )
      end

      reply = public_topic.posts.order(:post_number).last
      expect(reply.raw).to eq(
        I18n.t("discourse_ai.llm_credit_allocation.limit_exceeded_user", reset_time: ""),
      )
    end

    it "revises the existing reply keeping a revision instead of creating a duplicate post" do
      expect {
        DiscourseAi::Completions::Llm.with_prepared_responses(["This is the second answer"]) do
          playground.reply_to(prompt_post, existing_reply_post: bot_reply)
        end
      }.not_to change { public_topic.reload.posts.count }

      bot_reply.reload
      expect(bot_reply.raw).to eq("This is the second answer")
      expect(bot_reply.revisions.count).to eq(1)
      expect(bot_reply.custom_fields[DiscourseAi::AiBot::POST_AI_LLM_MODEL_ID_FIELD].to_i).to eq(
        claude_2.id,
      )
    end

    it "raises when the existing reply belongs to a different topic" do
      other_topic_reply = Fabricate(:post, user: bot_user)

      expect {
        playground.reply_to(prompt_post, existing_reply_post: other_topic_reply)
      }.to raise_error(Discourse::InvalidParameters)
    end

    it "preserves the existing author when retrying a historical reply" do
      historical_user = Fabricate(:user, id: ::BotUser.new(DiscourseAi::PLUGIN_NAME).next_id)
      historical_model = Fabricate(:llm_model)
      historical_model.update_column(:user_id, historical_user.id)
      historical_reply =
        Fabricate(
          :post,
          topic: public_topic,
          user: historical_user,
          raw: "Old answer",
          custom_fields: {
            DiscourseAi::AiBot::POST_AI_LLM_NAME_FIELD => historical_model.display_name,
          },
        )

      historical_model.destroy!

      DiscourseAi::Completions::Llm.with_prepared_responses(["Regenerated answer"]) do
        playground.reply_to(prompt_post, existing_reply_post: historical_reply)
      end

      expect(historical_reply.reload.raw).to eq("Regenerated answer")
      expect(historical_reply.user).to eq(historical_user)
    end

    it "rejects retrying an arbitrary human post" do
      human_reply = Fabricate(:post, topic: public_topic, user: user, raw: "Human answer")

      expect { playground.reply_to(prompt_post, existing_reply_post: human_reply) }.to raise_error(
        Discourse::InvalidParameters,
      )

      expect(human_reply.reload.raw).to eq("Human answer")
    end
  end
end
