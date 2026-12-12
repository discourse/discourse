# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Bot do
  subject(:bot) { described_class.as(admin, agent: DiscourseAi::Agents::General.new, model: gpt_4) }

  fab!(:admin)
  fab!(:gpt_4) { Fabricate(:llm_model, name: "gpt-4") }
  fab!(:fake) { Fabricate(:llm_model, name: "fake", provider: "fake") }
  fab!(:user)

  let(:bot_user) { admin }

  before { prepare_ai_bot_fixtures(bots: [gpt_4]) }

  let(:function_call) { <<~TEXT }
    Let me try using a function to get more info:<function_calls>
    <invoke>
    <tool_name>categories</tool_name>
    </invoke>
    </function_calls>
  TEXT

  let(:response) { "As expected, your forum has multiple tags" }

  let(:llm_responses) { [function_call, response] }

  describe ".effective_max_turn_tokens" do
    it "defaults to a fixed allowance while keeping explicit allowances exact" do
      expect(described_class.effective_max_turn_tokens(8000)).to eq(8000)
      expect(described_class.effective_max_turn_tokens(10)).to eq(10)
      expect(described_class.effective_max_turn_tokens(nil)).to eq(500_000)
      expect(described_class.effective_max_turn_tokens(0)).to eq(500_000)
    end
  end

  describe "#reply" do
    it "loads selected tools for one conversational turn without offering unavailable tools" do
      record =
        Fabricate(
          :ai_agent,
          tools:
            [["Time", {}, true]] +
              %w[
                ListCategories
                ListTags
                ListMcpActivity
                Search
                Read
                ReadPost
                FindCategory
                ListUsers
                FlagPost
                CloseTopic
                LockPost
                EditPost
                EditCategory
                RandomPicker
              ],
        )
      agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "List public categories and popular tags" }],
          allow_tool_discovery: true,
        )
      time =
        DiscourseAi::Completions::ToolCall.new(
          id: "time",
          name: "time",
          parameters: {
            timezone: "UTC",
          },
        )
      discover =
        DiscourseAi::Completions::ToolCall.new(
          id: "discover",
          name: "tool_discovery",
          parameters: {
            queries: %w[categories tags list_mcp_activity read_site_setting],
          },
        )
      categories =
        DiscourseAi::Completions::ToolCall.new(id: "cats", name: "categories", parameters: {})

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [time, discover, categories, "Done"],
      ) do |_, _, prompts|
        expect(agent_bot.reply(context).last.first).to eq("Done")
        expect(prompts.first.tools.map(&:name)).to include("tool_discovery", "search", "time")
        expect(prompts.first.tool_choice).to eq("time")
        expect(prompts.first.tools.map(&:name)).not_to include("categories", "tags")
        expect(prompts[2].tools.map(&:name)).to include("categories", "tags")
        expect(prompts[2].tools.map(&:name)).not_to include(
          "list_mcp_activity",
          "read_site_setting",
        )
      end

      tags = DiscourseAi::Completions::ToolCall.new(id: "tags", name: "tags", parameters: {})
      discover_tags =
        DiscourseAi::Completions::ToolCall.new(
          id: "discover-tags",
          name: "tool_discovery",
          parameters: {
            queries: ["tags"],
          },
        )
      retry_categories =
        DiscourseAi::Completions::ToolCall.new(
          id: "retry-categories",
          name: "categories",
          parameters: {
          },
        )
      unselected =
        DiscourseAi::Completions::ToolCall.new(
          id: "unselected",
          name: "read_site_setting",
          parameters: {
          },
        )
      discarded_thinking =
        DiscourseAi::Completions::Thinking.new(
          message: "Thinking from the discarded attempt",
          provider_info: {
            anthropic: {
              signature: "discarded-signature",
            },
          },
        )
      retry_thinking =
        DiscourseAi::Completions::Thinking.new(
          message: "Thinking from the retry",
          provider_info: {
            anthropic: {
              signature: "retry-signature",
            },
          },
        )
      DiscourseAi::Completions::Llm.with_prepared_responses(
        [
          [discarded_thinking, tags, unselected],
          [discover_tags, categories],
          [retry_thinking, retry_categories],
          "Another reply",
        ],
      ) do |_, _, prompts|
        result = agent_bot.reply(context)
        expect(prompts.first.tools.map(&:name)).not_to include("categories", "tags")
        expect(prompts[1].tools.map(&:name)).to include("tags")
        expect(prompts[1].tools.map(&:name)).not_to include("categories", "read_site_setting")
        expect(prompts[2].tools.map(&:name)).to include("categories", "tags")
        expect(prompts[2].tools.map(&:name)).not_to include("read_site_setting")
        calls = result.select { |entry| entry[2] == "tool_call" }
        expect(calls.map { |entry| [entry[3], entry[1]] }).to eq(
          [%w[tool_discovery discover-tags], %w[categories retry-categories]],
        )
        expect(calls.last[4]).to eq(retry_thinking.as_json)
        expect(result.last.first).to eq("Another reply")
      end
    end

    it "shows a message when discovery cannot load another tool and the final answer is empty" do
      record =
        Fabricate(
          :ai_agent,
          tools: %w[
            Time
            ListCategories
            ListTags
            ListMcpActivity
            Search
            Read
            ReadPost
            FindCategory
            ListUsers
            FlagPost
            CloseTopic
            LockPost
            EditPost
            EditCategory
            RandomPicker
          ],
        )
      agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "List public categories and popular tags" }],
          allow_tool_discovery: true,
        )
      calls =
        %w[tags categories].map do |name|
          DiscourseAi::Completions::ToolCall.new(id: name, name:, parameters: {})
        end

      stub_const(DiscourseAi::Agents::ToolDiscovery, :MAX_LOADED_TOOLS, 1) do
        responses = [calls.first, ["Let me check the categories.", calls.last], calls.last, ""]
        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do |_, _, prompts|
          streamed = +""
          result = agent_bot.reply(context) { |partial| streamed << partial }
          expect(prompts.map(&:tool_choice)).to eq([nil, nil, nil, :none])
          expect(prompts.last.tools.map(&:name)).not_to include("categories")
          fallback = I18n.t("discourse_ai.ai_bot.tool_discovery_failed")
          expect(streamed).to eq("Let me check the categories.\n\n#{fallback}")
          expect(result.map(&:first)).to eq(["Let me check the categories.", fallback])
        end
      end
    end

    context "with on-demand tools" do
      let(:discovery_context) do
        DiscourseAi::Agents::BotContext.new(
          user:,
          messages: [{ type: :user, content: "List popular tags" }],
          allow_tool_discovery: true,
        )
      end
      let(:tags) do
        DiscourseAi::Completions::ToolCall.new(id: "tags", name: "tags", parameters: {})
      end

      around do |example|
        stub_const(DiscourseAi::Agents::ToolDiscovery, :MINIMUM_SELECTED_TOOLS, 2) { example.run }
      end

      it "loads a custom tool on demand while keeping a custom prompt hook upfront" do
        custom_tool =
          Fabricate(
            :ai_tool,
            enabled: true,
            script: "function invoke() { return { status: 'ready' }; }",
          )
        prompt_tool =
          Fabricate(
            :ai_tool,
            enabled: true,
            name: "Prompt instructions",
            tool_name: "prompt_instructions",
            script: "function customSystemMessage() { return 'Use the forum timezone.'; }",
          )
        record =
          Fabricate(
            :ai_agent,
            tools: ["custom-#{custom_tool.id}", "custom-#{prompt_tool.id}", "ListTags"],
          )
        agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)
        discover =
          DiscourseAi::Completions::ToolCall.new(
            id: "discover",
            name: "tool_discovery",
            parameters: {
              queries: [custom_tool.tool_name],
            },
          )
        invoke =
          DiscourseAi::Completions::ToolCall.new(
            id: "invoke",
            name: custom_tool.tool_name,
            parameters: {
            },
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [discover, invoke, "Done"],
        ) do |_, _, prompts|
          expect(agent_bot.reply(discovery_context).last.first).to eq("Done")
          expect(prompts.first.tools.map(&:name)).to contain_exactly(
            "tool_discovery",
            prompt_tool.tool_name,
          )
          expect(prompts.first.messages.first[:content]).to include("Use the forum timezone.")
          expect(prompts[1].tools.map(&:name)).to contain_exactly(
            "tool_discovery",
            prompt_tool.tool_name,
            custom_tool.tool_name,
          )
          expect(prompts.last.messages).to include(
            a_hash_including(
              type: :tool,
              name: custom_tool.tool_name,
              content: { status: "ready" }.to_json,
            ),
          )
        end
      end

      it "loads a selected MCP tool when connector tools reach the discovery threshold" do
        server = Fabricate(:ai_mcp_server, auth_type: "none")
        record = Fabricate(:ai_agent, tools: ["ListTags"])
        record.ai_agent_mcp_servers.create!(
          ai_mcp_server: server,
          selected_tool_names: ["search_issues"],
        )
        AiMcpServer.stubs(:validate_hostname_public!).returns(true)
        stub_request(:post, server.url).to_return do |request|
          result =
            case JSON.parse(request.body)["method"]
            when "server/discover"
              { supportedVersions: ["2026-07-28"], capabilities: { tools: {} } }
            when "tools/list"
              {
                tools:
                  %w[search_issues search_projects].map do |name|
                    { name:, inputSchema: { type: "object" } }
                  end,
              }
            when "tools/call"
              { content: [{ type: "text", text: "Found one issue" }] }
            end
          { status: 200, body: { jsonrpc: "2.0", result: }.to_json }
        end
        agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)
        discover =
          DiscourseAi::Completions::ToolCall.new(
            id: "discover-mcp",
            name: "tool_discovery",
            parameters: {
              queries: %w[search_issues search_projects],
            },
          )
        search =
          DiscourseAi::Completions::ToolCall.new(
            id: "search-issues",
            name: "search_issues",
            parameters: {
            },
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [discover, search, "Done"],
        ) do |_, _, prompts|
          result = agent_bot.reply(discovery_context)
          expect(prompts.first.tools.map(&:name)).to contain_exactly("tool_discovery")
          expect(prompts.first.messages.first[:content]).to include("search_issues", "tags")
          expect(prompts.first.messages.first[:content]).not_to include("search_projects")
          expect(prompts[1].tools.map(&:name)).to contain_exactly("tool_discovery", "search_issues")
          expect(result).to include(
            a_collection_including({ result: "Found one issue" }.to_json, "tool", "search_issues"),
          )
        end
      end

      it "lets the model find and call the right tool after using an unknown name" do
        record = Fabricate(:ai_agent, tools: %w[ListCategories ListTags])
        agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)
        unknown =
          DiscourseAi::Completions::ToolCall.new(id: "unknown", name: "list_tags", parameters: {})
        discover =
          DiscourseAi::Completions::ToolCall.new(
            id: "discovery",
            name: "tool_discovery",
            parameters: {
              queries: ["tags"],
            },
          )
        answer = "Here are the popular tags."

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [unknown, discover, tags, answer],
        ) do |_, _, prompts|
          result = agent_bot.reply(discovery_context)
          expect(prompts[1].tool_choice).to be_nil
          expect(result.select { |entry| entry[2] == "tool" }.map { |entry| entry[3] }).to eq(
            %w[tool_discovery tags],
          )
          expect(result.last.first).to eq(answer)
        end
      end

      it "shows a message if the completion limit stops recovery and the final answer is blank" do
        record = Fabricate(:ai_agent, tools: %w[ListCategories ListTags])
        agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)

        stub_const(DiscourseAi::Agents::SubagentExecutionState, :MAX_COMPLETIONS, 2) do
          DiscourseAi::Completions::Llm.with_prepared_responses([tags, ""]) do |_, _, prompts|
            result = agent_bot.reply(discovery_context)
            expect(prompts.map(&:tool_choice)).to eq([nil, :none])
            expect(result.last.first).to eq(I18n.t("discourse_ai.ai_bot.tool_discovery_failed"))
          end
        end
      end

      it "does not load a deferred tool when the model was required to call a forced tool" do
        record = Fabricate(:ai_agent, tools: [["Time", {}, true], "ListTags"])
        agent_bot = described_class.as(bot_user, agent: record.class_instance.new, model: gpt_4)

        DiscourseAi::Completions::Llm.with_prepared_responses([tags, ""]) do |_, _, prompts|
          result = agent_bot.reply(discovery_context)
          expect(prompts.map(&:tool_choice)).to eq(["time", :none])
          expect(prompts.last.tools.map(&:name)).not_to include("tags")
          expect(result.last.first).to eq(I18n.t("discourse_ai.ai_bot.tool_discovery_failed"))
        end
      end
    end

    it "disables tools and requests one final explanation after repeated MCP failures" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "Fix the theme" }],
        )
      3.times do
        context.record_mcp_failure(
          server_id: 1,
          tool_name: "discourse_update_theme",
          message: "Invalid source",
        )
      end
      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["The theme was not changed because the source was invalid."],
      ) do |canned, _, prompts|
        bot.reply(context)
        expect(canned.completions).to eq(1)
        expect(prompts.last.tool_choice).to eq(:none)
        expect(prompts.last.messages.last[:content]).to eq(
          described_class::MCP_FAILURE_FINAL_ANSWER_HINT,
        )
      end
    end

    it "replays parallel Gemini Interactions tool calls before their results" do
      model = Fabricate(:gemini_interactions_model)
      agent_bot = described_class.as(bot_user, agent: DiscourseAi::Agents::General.new, model:)
      context =
        DiscourseAi::Agents::BotContext.new(
          messages: [{ type: :user, content: "List categories and tags" }],
          user: admin,
        )
      calls =
        %w[categories tags].map do |name|
          DiscourseAi::Completions::ToolCall.new(id: name, name:, parameters: {})
        end

      DiscourseAi::Completions::Llm.with_prepared_responses([calls, "Done"]) do |_, _, prompts|
        result = agent_bot.reply(context)
        expect(
          prompts.last.messages.last(4).map { |message| message.values_at(:type, :name) },
        ).to eq(
          [
            [:tool_call, "categories"],
            [:tool_call, "tags"],
            [:tool, "categories"],
            [:tool, "tags"],
          ],
        )
        expect(result.filter_map { |entry| entry[2] }).to eq(%w[tool_call tool_call tool tool])
      end
    end

    it "clears the MCP failure limit when a reused context starts a new root turn" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "Fix the theme" }],
        )
      3.times do
        context.record_mcp_failure(
          server_id: 1,
          tool_name: "discourse_update_theme",
          message: "Invalid source",
        )
      end
      DiscourseAi::Completions::Llm.with_prepared_responses(["Not changed."]) { bot.reply(context) }
      expect(context.mcp_failure_limit_reached?).to eq(true)

      DiscourseAi::Completions::Llm.with_prepared_responses(["Hello again."]) do |_, _, prompts|
        bot.reply(context)
        expect(context.mcp_failure_limit_reached?).to eq(false)
        expect(prompts.last.tool_choice).not_to eq(:none)
        expect(prompts.last.messages.map { |m| m[:content] }).not_to include(
          described_class::MCP_FAILURE_FINAL_ANSWER_HINT,
        )
      end
    end

    it "sets top_p, temperature, and thinking_effort params" do
      SiteSetting.ai_llm_temperature_top_p_enabled = true
      DiscourseAi::Completions::Endpoints::Fake.delays = []
      DiscourseAi::Completions::Endpoints::Fake.last_call = nil

      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!

      bot_user = admin
      AiAgent.create!(
        name: "TestAgent",
        top_p: 0.5,
        temperature: 0.4,
        thinking_effort: "high",
        system_prompt: "test",
        description: "test",
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      )

      agentClass = DiscourseAi::Agents::Agent.find_by(user: admin, name: "TestAgent")

      bot = described_class.as(bot_user, agent: agentClass.new, model: fake)
      bot.reply(
        DiscourseAi::Agents::BotContext.new(messages: [{ type: :user, content: "test" }]),
      ) { |_partial, _cancel, _placeholder| }

      last_call = DiscourseAi::Completions::Endpoints::Fake.last_call
      expect(last_call[:model_params]).to include(
        top_p: 0.5,
        temperature: 0.4,
        thinking_effort: "high",
      )
    end

    it "sends no max_tokens when neither the caller nor the model configures a limit" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "test" }],
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(["Answer"]) do |_, _, _, options|
        bot.reply(context) { |_partial| }

        expect(options.last[:max_tokens]).to be_nil
      end
    end

    it "admits child generations on unconfigured Anthropic models below the model cap" do
      anthropic = Fabricate(:anthropic_model)
      child_bot =
        described_class.as(bot_user, agent: DiscourseAi::Agents::General.new, model: anthropic)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "test" }],
          subagent_depth: 1,
          turn_token_budget: 2000,
        )

      raw = nil
      DiscourseAi::Completions::Llm.with_prepared_responses(["Answer"]) do
        raw = child_bot.reply(context) { |_partial| }
      end

      expect(raw.map(&:first)).to include("Answer")
    end

    it "requests Gemini thought summaries when thinking is shown" do
      gemini = Fabricate(:gemini_model)
      captured_kwargs = []
      bot = described_class.as(bot_user, agent: DiscourseAi::Agents::General.new, model: gemini)
      context =
        DiscourseAi::Agents::BotContext.new(
          messages: [{ type: :user, content: "test" }],
          skip_show_thinking: false,
        )

      allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
        :generate,
      ) do |_, *_args, **kwargs|
        captured_kwargs << kwargs
        "Answer"
      end

      bot.reply(context) { |_partial| }

      expect(captured_kwargs.first[:extra_model_params]).to include(include_thought_summaries: true)
    end

    it "does not request Gemini thought summaries when thinking is hidden" do
      gemini = Fabricate(:gemini_model)
      captured_kwargs = []
      bot = described_class.as(bot_user, agent: DiscourseAi::Agents::General.new, model: gemini)
      context =
        DiscourseAi::Agents::BotContext.new(
          messages: [{ type: :user, content: "test" }],
          skip_show_thinking: true,
        )

      allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
        :generate,
      ) do |_, *_args, **kwargs|
        captured_kwargs << kwargs
        "Answer"
      end

      bot.reply(context) { |_partial| }

      expect(captured_kwargs.first[:extra_model_params]).to be_nil
    end

    it "adds subagent attribution without leaking unrelated context metadata" do
      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "test" }],
          feature_context: {
            :source => "context",
            "subagent_depth" => 1,
            "subagent_agent_id" => 7,
            "workflow_id" => "17",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Done"],
      ) do |_endpoint, _llm, _, options|
        bot.reply(
          context,
          llm_args: {
            feature_context: {
              post_id: 42,
              source: "caller",
              subagent_depth: 99,
            },
          },
        )

        expect(options.first[:feature_context]).to eq(
          "post_id" => 42,
          "source" => "caller",
          "subagent_depth" => 1,
          "subagent_agent_id" => 7,
          "workflow_id" => "17",
        )
      end
    end

    it "uses the reserved final completion when the shared completion budget is exhausted" do
      execution_context =
        DiscourseAi::Completions::ExecutionContext.new(
          token_usage_tracker: DiscourseAi::Completions::TokenUsageTracker.new,
        )
      state =
        DiscourseAi::Agents::SubagentExecutionState.new(
          execution_context: execution_context,
          root_token_budget: 10_000,
        )
      (DiscourseAi::Agents::SubagentExecutionState::MAX_COMPLETIONS - 1).times do
        expect(state.reserve_completion).to eq(true)
      end

      context =
        DiscourseAi::Agents::BotContext.new(
          user: user,
          messages: [{ type: :user, content: "test" }],
          execution_context: execution_context,
          subagent_execution_state: state,
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        ["Final answer"],
      ) do |_endpoint, _llm, prompts|
        bot.reply(context)

        expect(prompts.first.tool_choice).to eq(:none)
        expect(prompts.first.messages.last[:content]).to eq(
          described_class::COMPLETION_LIMIT_FINAL_ANSWER_HINT,
        )
      end
    end

    context "when using function chaining" do
      it "yields a loading placeholder while proceeds to invoke the command" do
        tool = DiscourseAi::Agents::Tools::ListCategories.new({}, bot_user: nil, llm: nil)
        partial_placeholder = +<<~HTML
        <details>
          <summary>#{tool.summary}</summary>
          <p></p>
        </details>
        <span></span>

        HTML

        context =
          DiscourseAi::Agents::BotContext.new(
            messages: [{ type: :user, content: "Does my site has tags?" }],
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(llm_responses) do
          bot.reply(context) do |_bot_reply_post, cancel, placeholder|
            expect(placeholder).to eq(partial_placeholder) if placeholder
          end
        end
      end

      it "reports tool progress to the context callback when thinking is hidden" do
        progress = []
        context =
          DiscourseAi::Agents::BotContext.new(
            messages: [{ type: :user, content: "Find posts about tags" }],
            skip_show_thinking: true,
          )
        context.tool_progress_callback = ->(tool, message) { progress << [tool.name, message] }
        tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "search",
            id: "search",
            parameters: {
              search_query: "tags",
            },
          )

        DiscourseAi::Completions::Llm.with_prepared_responses([tool_call, "Found them"]) do
          bot.reply(context) { |_partial| }
        end

        expect(progress).to eq([["search", I18n.t("discourse_ai.ai_bot.searching", query: "tags")]])
      end

      it "tells the context callback when a tool starts, before it runs" do
        events = []
        context =
          DiscourseAi::Agents::BotContext.new(
            messages: [{ type: :user, content: "Find posts about tags" }],
            skip_show_thinking: true,
          )
        context.tool_started_callback = ->(tool) { events << [:started, tool.name, tool.summary] }
        context.tool_progress_callback = ->(tool, _message) { events << [:progress, tool.name] }
        tool_call =
          DiscourseAi::Completions::ToolCall.new(
            name: "search",
            id: "search",
            parameters: {
              search_query: "tags",
            },
          )

        DiscourseAi::Completions::Llm.with_prepared_responses([tool_call, "Found them"]) do
          bot.reply(context) { |_partial| }
        end

        expect(events).to eq(
          [
            [:started, "search", I18n.t("discourse_ai.ai_bot.tool_summary.search")],
            [:progress, "search"],
          ],
        )
      end
    end

    context "with tool invocation limits" do
      fab!(:agent_record) do
        Fabricate(
          :ai_agent,
          tools: [["Search", { "max_results" => 3, "max_invocations" => 1 }, false]],
        )
      end

      it "keeps delegation available after a limited evidence tool is exhausted" do
        Group.refresh_automatic_groups!
        child =
          Fabricate(
            :ai_agent,
            default_llm_id: gpt_4.id,
            allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          )
        parent =
          Fabricate(
            :ai_agent,
            default_llm_id: gpt_4.id,
            allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
            subagent_ids: [child.id],
            tools: [["Search", { "max_results" => 3, "max_invocations" => 1 }, false]],
          )
        search_call =
          DiscourseAi::Completions::ToolCall.new(
            id: "search-1",
            name: "search",
            parameters: {
              search_query: "distinctive phrase",
            },
          )
        spawn_call =
          DiscourseAi::Completions::ToolCall.new(
            id: "spawn-1",
            name: "spawn_agent",
            parameters: {
              agent_id: child.id,
              prompt: "Check the evidence",
            },
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            user: user,
            messages: [{ type: :user, content: "Verify this" }],
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [search_call, spawn_call, "Child result", "Final answer"],
        ) do |_endpoint, _llm, prompts|
          agent_bot = described_class.as(bot_user, agent: parent.class_instance.new, model: gpt_4)
          raw_context = agent_bot.reply(context) { |_partial| }

          expect(raw_context.last.first).to eq("Final answer")
          expect(prompts[1].tool_choice).not_to eq(:none)
          expect(prompts.last.tool_choice).not_to eq(:none)
        end
      end

      it "runs one invocation and requests a final answer when a model emits parallel calls" do
        first_tool_call =
          DiscourseAi::Completions::ToolCall.new(
            id: "call_1",
            name: "search",
            parameters: {
              search_query: "distinctive phrase",
            },
          )
        second_tool_call =
          DiscourseAi::Completions::ToolCall.new(
            id: "call_2",
            name: "search",
            parameters: {
              search_query: "rephrased distinctive phrase",
            },
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            user: user,
            messages: [{ type: :user, content: "Find the source" }],
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(
          [[first_tool_call, second_tool_call], "Final answer"],
        ) do |_endpoint, _llm, prompts|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          raw_context = agent_bot.reply(context) { |_partial| }
          tool_results = prompts.last.messages.select { |message| message[:type] == :tool }

          expect(raw_context.last.first).to eq("Final answer")
          expect(prompts.map(&:tool_choice)).to eq([nil, :none])
          expect(tool_results.length).to eq(2)
          expect(
            tool_results.count { |result| JSON.parse(result[:content])["status"] == "error" },
          ).to eq(1)
          expect(prompts.last.messages.last).to eq(
            type: :user,
            content: described_class::TOOL_INVOCATION_BUDGET_FINAL_ANSWER_HINT,
          )
        end
      end
    end

    context "with token budget execution" do
      fab!(:agent_record) do
        Fabricate(
          :ai_agent,
          max_turn_tokens: 5000,
          compression_threshold: 80,
          tools: [["ListCategories", nil, false]],
        )
      end

      let(:agent_class) { agent_record.class_instance }

      shared_examples "admitted output within a tight context window" do |mode:|
        it "prepares tight-window #{mode} calls with their admitted output instead of the model ceiling" do
          gpt_4.update!(max_prompt_tokens: 16_000, max_output_tokens: 12_000)
          agent_record.update!(
            max_turn_tokens: 4000,
            tools: mode == :tools ? [["ListCategories", nil, false]] : [],
          )
          execution =
            DiscourseAi::Completions::ExecutionContext.new(
              work_budget:
                DiscourseAi::Completions::TurnWorkBudget.new(
                  limit: 4000,
                  used: mode == :final ? 4000 : 0,
                ),
            )
          context =
            DiscourseAi::Agents::BotContext.new(
              user: user,
              messages: [{ type: :user, content: "input " * 8000 }],
            )
          DiscourseAi::Completions::Llm.with_prepared_responses(
            ["Fitting answer"],
          ) do |_, _, prompts, options|
            agent_bot =
              described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
            expect(agent_bot.reply(context, execution_context: execution).last.first).to eq(
              "Fitting answer",
            )
            expect(options.map { |option| option[:max_tokens] }).to eq(
              [mode == :tools ? 2000 : mode == :final ? 4096 : 4000],
            )
            expect(options.map { |option| option[:feature_name] }).to eq(["bot"])
            expect(prompts.first.tool_choice).to eq(mode == :final ? :none : nil)
            expect(context.execution_context.work_budget.limit).to eq(4000)
            expect(context.execution_context.work_budget.used).to eq(
              (mode == :final ? 4000 : 0) + agent_bot.llm.tokenizer.size("Fitting answer"),
            )
            expect(
              DiscourseAi::Completions::PromptMessagesBuilder.message_text(
                prompts.first.messages[1],
              ),
            ).to include(context.messages.first[:content])
            expect(execution.work_budget.limit).to eq(4000)
          end
        end
      end

      context "with text output" do
        include_examples "admitted output within a tight context window", mode: :text
      end

      context "with tool output" do
        include_examples "admitted output within a tight context window", mode: :tools
      end

      context "with a final reply" do
        include_examples "admitted output within a tight context window", mode: :final
      end

      it "starts fresh work for a second root reply while retaining the actual usage tracker" do
        agent_record.update!(max_turn_tokens: 4000, tools: [])
        execution = DiscourseAi::Completions::ExecutionContext.new
        context =
          DiscourseAi::Agents::BotContext.new(
            user: user,
            messages: [{ type: :user, content: "Answer" }],
          )
        agent_bot =
          described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
        DiscourseAi::Completions::Llm.with_prepared_responses(%w[First Second Third]) do
          agent_bot.reply(context, execution_context: execution)
          first_work = context.execution_context.work_budget
          first_work.debit(5000, event_id: "exhausted previous turn")
          tracker = context.execution_context.token_usage_tracker
          tracker.add_effective(request: 10, response: 20)
          agent_bot.reply(context, execution_context: execution)
          expect(context.execution_context.work_budget.used).to eq(
            agent_bot.llm.tokenizer.size("Second"),
          )
          expect(context.execution_context.work_budget.limit).to eq(4000)
          expect(context.execution_context.token_usage_tracker).to eq(tracker)
          expect(tracker.total).to eq(30)
          agent_bot.reply(context)
          expect(context.execution_context.work_budget.used).to eq(
            agent_bot.llm.tokenizer.size("Third"),
          )
          expect(first_work.used).to be > 4000
        end
      end

      it "keeps the final claim available when the provider cannot honor the final output ceiling" do
        execution =
          DiscourseAi::Completions::ExecutionContext.new(
            work_budget: DiscourseAi::Completions::TurnWorkBudget.new(limit: 4000, used: 4000),
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            user: user,
            messages: [{ type: :user, content: "Answer" }],
          )
        # Simulate a provider whose mandatory reasoning cannot be disabled for finalization.
        allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
          :prompt_capacity,
        ).and_return([100, 20_000, 8192])
        DiscourseAi::Completions::Llm.with_prepared_responses([]) do |canned|
          expect {
            described_class.as(
              bot_user,
              agent: agent_record.class_instance.new,
              model: gpt_4,
            ).reply(context, execution_context: execution)
          }.to raise_error(
            DiscourseAi::Completions::ContextPreparation::Error,
            /final_output_limit/,
          )
          expect(canned.completions).to eq(0)
        end
        expect(execution.work_budget.snapshot[:final_answer_claimed]).to eq(false)
        expect(execution.work_budget.remaining).to eq(0)
      end

      it "excludes imported history from work and counts two fresh identical reads" do
        gpt_4.update!(max_prompt_tokens: 200_000, max_output_tokens: 50_000)
        agent_record.update!(max_turn_tokens: 4000, compression_threshold: 50)
        history = "Earlier evidence " * 1000
        calls =
          2.times.map do |index|
            DiscourseAi::Completions::ToolCall.new(
              id: "read-#{index}",
              name: "categories",
              parameters: {
              },
            )
          end
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [*calls, "Final answer"],
        ) do |canned, _, prompts|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(
              user: user,
              messages: [
                { type: :user, content: "Earlier request" },
                { type: :model, content: history },
                { type: :user, content: "Read twice" },
              ],
            )
          raw = agent_bot.reply(context)
          evidence = raw.select { |entry| entry[2] == "tool" }.map(&:first)
          expect(evidence.size).to eq(2)
          expect(evidence.first).to eq(evidence.second)
          tokenizer = agent_bot.llm.tokenizer
          generations =
            [*calls, "Final answer"].sum do |part|
              output = DiscourseAi::Completions::GeneratedOutput.new
              output << part
              output.size(tokenizer)
            end
          expect(context.execution_context.work_budget.used).to eq(
            generations + evidence.sum { |text| tokenizer.size(text) },
          )
          expect(context.execution_context.work_budget.limit).to eq(4000)
          expect(canned.completions).to eq(3)
          expect(prompts.map(&:tool_choice)).to eq([nil, nil, nil])
        end
        expect(agent_record.reload.max_turn_tokens).to eq(4000)
      end

      it "never passes an advancement cursor from a topic page that the batch cap omits" do
        agent_record.update!(tools: ["Read"])
        gpt_4.update!(max_prompt_tokens: 6000, max_output_tokens: 1000)
        topic = Fabricate(:topic)
        first_post = Fabricate(:post, topic:, raw: "First evidence " * 230)
        Fabricate(:post, topic:, raw: "Second evidence " * 230)
        Fabricate(:post, topic:, raw: "Third evidence " * 230)
        Fabricate(:post, topic:)
        call =
          DiscourseAi::Completions::ToolCall.new(
            id: "paged-read",
            name: "discourse_read_topic",
            parameters: {
              topic_id: topic.id,
              start_post_number: 1,
              post_limit: 3,
            },
          )
        context =
          DiscourseAi::Agents::BotContext.new(
            user:,
            messages: [{ type: :user, content: "Read a page of the topic" }],
          )
        bot = described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)

        DiscourseAi::Completions::Llm.with_prepared_responses([call, "Try a smaller page"]) do
          reader = bot.agent.find_tool(call, bot_user:, llm: bot.llm, context:)
          expect(reader.invoke).to include(:meta)

          raw = bot.reply(context)
          result = JSON.parse(raw.find { |entry| entry[2] == "tool" }.first)

          expect(result).to eq(
            "status" => "error",
            "error" => I18n.t("discourse_ai.ai_bot.forum_read.page_too_large"),
            "post_id" => first_post.id,
          )
        end
      end

      it "admits a huge tool result once and then gives only one bounded final answer" do
        result = { evidence: "External record QUARTZ-OTTER-731 " * 3000 }
        allow_any_instance_of(DiscourseAi::Agents::Tools::ListCategories).to receive(
          :invoke,
        ).and_return(result)
        gpt_4.update!(max_prompt_tokens: 200_000)
        call =
          DiscourseAi::Completions::ToolCall.new(
            id: "huge-read",
            name: "categories",
            parameters: {
            },
          )
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [call, "Bounded final"],
        ) do |canned, _, prompts, options|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(
              user: user,
              messages: [{ type: :user, content: "Read the evidence" }],
            )
          raw = agent_bot.reply(context)
          stored = raw.select { |entry| entry[2] == "tool" }.map(&:first)
          expect(stored).to contain_exactly(
            a_string_starting_with(result.to_json[0, 100]).and(including("characters omitted")),
          )
          expect(context.execution_context.work_budget.used).to be_between(
            5000,
            agent_bot.llm.tokenizer.size(result.to_json),
          ).exclusive
          expect(prompts.last.tool_choice).to eq(:none)
          expect(options.last[:max_response_tokens]).to be <=
            described_class::MAX_FINAL_ANSWER_TOKENS
          expect(options.last[:max_tokens]).to be <=
            described_class::MAX_FINAL_ANSWER_TOKENS +
              DiscourseAi::Completions::TurnWorkBudget::MAX_FINAL_THINKING_ALLOWANCE
          expect(options.last[:thinking_effort]).to eq("none")
          expect(canned.completions).to eq(2)
          expect(context.execution_context.work_budget.snapshot[:final_answer_claimed]).to eq(true)
        end
      end

      it "bounds parallel execution even when a model emits more tools than an admitted batch" do
        calls =
          52.times.map do |index|
            DiscourseAi::Completions::ToolCall.new(
              id: "batch-#{index}",
              name: "categories",
              parameters: {
              },
            )
          end
        DiscourseAi::Completions::Llm.with_prepared_responses(
          [calls, "Batch summary"],
        ) do |_, _, prompts|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(
              user: user,
              messages: [{ type: :user, content: "List many times" }],
            )
          raw = agent_bot.reply(context)
          results =
            raw.select { |entry| entry[2] == "tool" }.map { |entry| JSON.parse(entry.first) }
          expect(results.count { |result| result.key?("rows") }).to eq(50)
          expect(results.count { |result| result.key?("error") }).to eq(2)
          expect(prompts.last.tool_choice).to eq(:none)
          generation = DiscourseAi::Completions::GeneratedOutput.new
          calls.each { |call| generation << call }
          generation << "Batch summary"
          evidence =
            raw
              .select { |entry| entry[2] == "tool" }
              .sum { |entry| agent_bot.llm.tokenizer.size(entry.first) }
          expect(context.execution_context.work_budget.used).to eq(
            generation.size(agent_bot.llm.tokenizer) + evidence,
          )
        end
      end

      it "requests a final answer when the effective token budget is consumed" do
        gpt_4.update!(max_prompt_tokens: 9000)
        # budget=10000, first call adds 10000 tokens → reaches the threshold
        # and asks the second call to provide the final answer with tools disabled
        big_budget_agent =
          Fabricate(
            :ai_agent,
            max_turn_tokens: 10_000,
            compression_threshold: 80,
            tools: [["ListCategories", nil, false]],
          )

        klass = big_budget_agent.class_instance

        tool_call =
          DiscourseAi::Completions::ToolCall.new(id: "call_1", name: "categories", parameters: {})

        responses = [tool_call, "Done"]
        tool_choice_values = []
        prompt_messages = []

        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
          bot = described_class.as(bot_user, agent: klass.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(
              messages: [{ type: :user, content: "List categories" }],
            )

          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :generate,
          ).and_wrap_original do |original, *args, **kwargs, &blk|
            prompt_arg = args.first
            tool_choice_values << prompt_arg.tool_choice
            prompt_messages << prompt_arg.messages.map(&:dup)
            result = original.call(*args, **kwargs, &blk)
            if (tracker = kwargs[:execution_context]&.token_usage_tracker)
              tracker.add_effective(request: 8000, response: 2000)
              kwargs[:execution_context].work_budget.debit(10_000, event_id: SecureRandom.uuid)
            end
            result
          end

          bot.reply(context) { |_partial| }
        end

        expect(tool_choice_values.first).not_to eq(:none)
        expect(tool_choice_values.last).to eq(:none)
        expect(
          prompt_messages.map do |messages|
            messages.count do |message|
              message[:content] == described_class::TOKEN_BUDGET_FINAL_ANSWER_HINT
            end
          end,
        ).to eq([0, 1])
        expect(prompt_messages.last.last).to eq(
          type: :user,
          content: described_class::TOKEN_BUDGET_FINAL_ANSWER_HINT,
        )
      end

      it "allows a final response when the tracker starts at the token budget" do
        tracker =
          DiscourseAi::Completions::TokenUsageTracker.new(
            base_request: described_class.effective_max_turn_tokens(5000),
            base_response: 0,
          )
        execution_context =
          DiscourseAi::Completions::ExecutionContext.new(
            token_usage_tracker: tracker,
            work_budget: DiscourseAi::Completions::TurnWorkBudget.new(limit: 5000, used: 5000),
          )
        final_prompt = nil
        call_count = 0

        DiscourseAi::Completions::Llm.with_prepared_responses(["Final answer"]) do
          agent_bot = described_class.as(bot_user, agent: agent_class.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(messages: [{ type: :user, content: "Answer" }])

          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :generate,
          ).and_wrap_original do |original, *args, **kwargs, &blk|
            final_prompt = args.first
            call_count += 1
            original.call(*args, **kwargs, &blk)
          end

          agent_bot.reply(context, execution_context:) { |_partial| }
        end

        expect(call_count).to eq(1)
        expect(final_prompt.tool_choice).to eq(:none)
        expect(final_prompt.messages.last).to eq(
          type: :user,
          content: described_class::TOKEN_BUDGET_FINAL_ANSWER_HINT,
        )
      end

      it "defaults the work allowance to DEFAULT_MAX_TURN_TOKENS" do
        no_budget_agent =
          Fabricate(
            :ai_agent,
            max_turn_tokens: nil,
            compression_threshold: 80,
            tools: [["ListCategories", nil, false]],
          )

        klass = no_budget_agent.class_instance

        tool_call =
          DiscourseAi::Completions::ToolCall.new(id: "call_1", name: "categories", parameters: {})

        responses = [tool_call, "Final answer"]
        call_count = 0

        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
          agent_bot = described_class.as(bot_user, agent: klass.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(messages: [{ type: :user, content: "test" }])

          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :generate,
          ).and_wrap_original do |original, *args, **kwargs, &blk|
            call_count += 1
            result = original.call(*args, **kwargs, &blk)
            # New generation consumes the default work allowance.
            if (tracker = kwargs[:execution_context]&.token_usage_tracker)
              tracker.add_effective(request: 90_000, response: 30_000)
              kwargs[:execution_context].work_budget.debit(
                described_class::DEFAULT_MAX_TURN_TOKENS,
                event_id: SecureRandom.uuid,
              )
            end
            result
          end

          agent_bot.reply(context) { |_partial| }
        end

        expect(call_count).to eq(2)
      end

      it "rejects unknown capacity rather than trimming history" do
        DiscourseAi::Completions::Llm.with_prepared_responses(["Final answer"]) do |canned|
          agent_bot = described_class.as(bot_user, agent: agent_class.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(messages: [{ type: :user, content: "test" }])
          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :max_prompt_tokens,
          ).and_return(0)

          expect { agent_bot.reply(context) }.to raise_error(
            DiscourseAi::Completions::ContextPreparation::Error,
            /unknown_capacity/,
          )
          expect(canned.completions).to eq(0)
        end
      end

      it "retains a tool-heavy previous turn despite a small work allowance" do
        gpt_4.update!(max_prompt_tokens: 200_000)
        agent_record.update!(max_turn_tokens: 4000, compression_threshold: 50)
        large_result = "Record: amber inventory item checked. " * 2000
        messages = [
          { type: :user, content: "Remember QUARTZ-OTTER-731" },
          { type: :tool_call, id: "read", name: "read", content: '{"arguments":{}}' },
          { type: :tool, id: "read", name: "read", content: large_result },
          { type: :model, content: "DATA READ" },
          { type: :user, content: "What codeword?" },
        ]
        DiscourseAi::Completions::Llm.with_prepared_responses(
          ["QUARTZ-OTTER-731"],
        ) do |canned, _, prompts, options|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          agent_bot.reply(DiscourseAi::Agents::BotContext.new(messages: messages))

          expect(canned.completions).to eq(1)
          expect(options.first[:feature_name]).to eq("bot")
          expect(prompts.first.messages.drop(1)).to eq(messages)
          expect(prompts.first.skip_trim).to eq(true)
        end
      end

      it "prepares a completed turn before answering and persists the checkpoint and current request" do
        gpt_4.update!(max_prompt_tokens: 16_000)
        agent_record.update!(max_turn_tokens: 4000, compression_threshold: 50)
        large_result = "Record: amber inventory item checked. " * 1600
        latest_request = "What codeword?"
        messages = [
          { type: :user, content: "Remember QUARTZ-OTTER-731" },
          { type: :tool_call, id: "read", name: "read", content: '{"arguments":{}}' },
          { type: :tool, id: "read", name: "read", content: large_result },
          { type: :model, content: "DATA READ" },
          { type: :user, content: latest_request },
        ]
        DiscourseAi::Completions::Llm.with_prepared_responses(
          ["The user asked to remember QUARTZ-OTTER-731; the read succeeded.", "QUARTZ-OTTER-731"],
        ) do |_, _, prompts, options|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          context = DiscourseAi::Agents::BotContext.new(messages: messages, user: user)
          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :generate,
          ).and_wrap_original do |original, *args, **kwargs, &block|
            tracker = kwargs[:execution_context]&.token_usage_tracker
            maintenance = kwargs[:feature_name] == "context_compression"
            tracker&.add_effective(
              request: maintenance ? 10_000 : 3000,
              response: maintenance ? 200 : 100,
              preparation: maintenance,
            )
            original.call(*args, **kwargs, &block)
          end
          raw = agent_bot.reply(context)

          expect(options.map { |option| option[:feature_name] }).to eq(%w[context_compression bot])
          expect(options.first[:user]).to eq(user)
          expect(context.execution_context.token_usage_tracker.total).to eq(13_300)
          expect(prompts.last.tool_choice).not_to eq(:none)
          evidence = prompts.first.messages.last[:content]
          expect(evidence).to include("QUARTZ-OTTER-731", large_result)
          expect(evidence).not_to include(latest_request)
          expect(prompts.map(&:skip_trim)).to eq([true, true])
          expect(prompts.last.messages.last[:content]).to eq(latest_request)
          expect(raw.first[0]).to include("<compressed_context>")
          expect(raw.map(&:first)).to include(latest_request, "QUARTZ-OTTER-731")
        end
      end

      it "admits large current input without inflating the requested work allowance" do
        gpt_4.update!(max_prompt_tokens: 50_000)
        agent_record.update!(max_turn_tokens: 8000, compression_threshold: 50)
        context =
          DiscourseAi::Agents::BotContext.new(
            messages: [
              { type: :user, content: "Earlier request" },
              { type: :model, content: "Earlier evidence" },
              { type: :user, content: "input " * 30_000 },
            ],
          )
        DiscourseAi::Completions::Llm.with_prepared_responses(
          ["", "Answer using the full request"],
        ) do |_, _, prompts, options|
          agent_bot =
            described_class.as(bot_user, agent: agent_record.class_instance.new, model: gpt_4)
          agent_bot.reply(context)
          llm = agent_bot.llm
          input, _, output = llm.prompt_capacity(prompts.last)
          baseline = described_class.effective_max_turn_tokens(8000)

          expect(options.map { |option| option[:feature_name] }).to eq(%w[context_compression bot])
          expect(prompts.last.tool_choice).not_to eq(:none)
          expect(input + output).to be > baseline
          expect(context.subagent_execution_state.root_token_budget).to eq(8000)
          expect(context.execution_context.work_budget.used).to eq(
            agent_bot.llm.tokenizer.size("Answer using the full request"),
          )
          expect(agent_record.reload.max_turn_tokens).to eq(8000)
        end
      end

      it "forces a final text-only call after jumping past the token budget" do
        gpt_4.update!(max_prompt_tokens: 6000)
        small_budget_agent =
          Fabricate(
            :ai_agent,
            max_turn_tokens: 2000,
            compression_threshold: 80,
            tools: [["ListCategories", nil, false]],
          )

        klass = small_budget_agent.class_instance

        tool_call =
          DiscourseAi::Completions::ToolCall.new(id: "call_1", name: "categories", parameters: {})

        responses = [tool_call, "Here is my summary based on what I found."]
        call_count = 0
        prompt_messages = []
        tool_choice_values = []

        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
          bot = described_class.as(bot_user, agent: klass.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(
              messages: [{ type: :user, content: "List categories" }],
            )

          allow_any_instance_of(DiscourseAi::Completions::Llm).to receive(
            :generate,
          ).and_wrap_original do |original, *args, **kwargs, &blk|
            call_count += 1
            prompt_arg = args.first
            tool_choice_values << prompt_arg.tool_choice
            prompt_messages << prompt_arg.messages.map(&:dup)
            result = original.call(*args, **kwargs, &blk)
            if (tracker = kwargs[:execution_context]&.token_usage_tracker)
              tracker.add_effective(request: 8500, response: 500)
              kwargs[:execution_context].work_budget.debit(2500, event_id: SecureRandom.uuid)
            end
            result
          end

          bot.reply(context) { |_partial| }
        end

        expect(call_count).to eq(2)
        expect(tool_choice_values[0]).not_to eq(:none)
        expect(tool_choice_values[1]).to eq(:none)
        expect(prompt_messages.last.last).to eq(
          type: :user,
          content: described_class::TOKEN_BUDGET_FINAL_ANSWER_HINT,
        )
      end

      it "keeps the caller execution context intact on error" do
        responses = [RuntimeError.new("boom")]
        tracker = DiscourseAi::Completions::TokenUsageTracker.new
        execution_context =
          DiscourseAi::Completions::ExecutionContext.new(
            token_usage_tracker: tracker,
            work_budget: DiscourseAi::Completions::TurnWorkBudget.new(limit: 5000, used: 5000),
          )

        DiscourseAi::Completions::Llm.with_prepared_responses(responses) do
          bot = described_class.as(bot_user, agent: agent_class.new, model: gpt_4)
          context =
            DiscourseAi::Agents::BotContext.new(messages: [{ type: :user, content: "test" }])

          expect { bot.reply(context, execution_context:) { |_partial| } }.to raise_error(
            RuntimeError,
            "boom",
          )
          expect(execution_context.token_usage_tracker).to eq(tracker)
        end
      end
    end
  end

  describe "#invoke_tool with require_approval" do
    fab!(:topic)

    describe "limiting changes queued per request" do
      fab!(:admin_assistant) do
        load Rails.root.join("plugins/discourse-ai/db/fixtures/agents/603_ai_agents.rb") # rubocop:disable Discourse/Plugins/UseRequireRelative
        AiAgent.find(DiscourseAi::Agents::Agent.system_agents[DiscourseAi::Agents::AdminAssistant])
      end

      let(:limit) { DiscourseAi::Agents::AdminAssistant::MAX_PENDING_APPROVALS_PER_REQUEST }

      def create_category_call(index, name: "Category #{index}")
        DiscourseAi::Completions::ToolCall.new(
          id: "call_#{index}",
          name: "discourse_create_category",
          parameters: {
            name:,
            reason: "Requested by the administrator",
          },
        )
      end

      def reply_with(tool_calls)
        context =
          DiscourseAi::Agents::BotContext.new(
            user: admin,
            messages: [{ type: :user, content: "Create these categories" }],
          )
        context.admin_assistant_tool_groups = ["categories_tags"]

        DiscourseAi::Completions::Llm.with_prepared_responses([tool_calls]) do
          described_class
            .as(admin, agent: admin_assistant.class_instance.new, model: fake)
            .reply(context) { |_partial| }
        end
      end

      def tool_results(raw_context)
        raw_context.filter_map { |entry| JSON.parse(entry.first) if entry[2] == "tool" }
      end

      it "queues only the Admin Assistant's limit and tells the model what was left out" do
        raw_context = reply_with((1..limit + 2).map { |index| create_category_call(index) })

        statuses = tool_results(raw_context).map { |result| result["status"] }
        expect(statuses).to eq(["pending_approval"] * limit + ["error"] * 2)
        expect(tool_results(raw_context).last["error"]).to eq(
          I18n.t("discourse_ai.ai_bot.tool_errors.approval_limit_reached", count: limit),
        )
        expect(ReviewableAiToolAction.count).to eq(limit)
        expect(Category.where("name LIKE 'Category %'")).to be_empty
      end

      it "doesn't count invalid changes, which are rejected without being queued" do
        tool_calls = [
          create_category_call(0, name: ""),
          *(1..limit).map { |index| create_category_call(index) },
        ]

        raw_context = reply_with(tool_calls)

        expect(tool_results(raw_context).count { |result| result["status"] == "error" }).to eq(1)
        expect(ReviewableAiToolAction.count).to eq(limit)
      end
    end

    it "doesn't limit how many changes other agents queue" do
      expect(DiscourseAi::Agents::General.new.max_pending_approvals_per_request).to be_nil
    end

    it "creates a reviewable instead of executing when require_approval is true" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!

      AiAgent.create!(
        name: "ApprovalAgent",
        system_prompt: "test",
        description: "test",
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        require_approval: true,
      )

      agent_class = DiscourseAi::Agents::Agent.find_by(user: admin, name: "ApprovalAgent")
      test_bot_user = admin
      bot = described_class.as(test_bot_user, agent: agent_class.new, model: fake)

      tool =
        DiscourseAi::Agents::Tools::CloseTopic.new(
          { topic_id: topic.id, closed: true, reason: "Off-topic" },
          agent_options: {
            "max_closes" => "1",
          },
          bot_user: test_bot_user,
          llm: bot.llm,
        )

      context = DiscourseAi::Agents::BotContext.new(messages: [])
      started = []
      context.tool_started_callback = ->(started_tool) { started << started_tool.name }

      result = bot.send(:invoke_tool, tool, context) { |*args| }

      expect(result[:status]).to eq("pending_approval")
      expect(started).to be_empty
      expect(topic.reload.closed).to eq(false)
      expect(AiToolAction.last).to have_attributes(
        tool_name: "close_topic",
        tool_options: {
          "max_closes" => "1",
        },
      )
      expect(ReviewableAiToolAction.count).to eq(1)
    end

    it "rejects a site setting change requested by a moderator before queueing it" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!
      moderator = Fabricate(:moderator)

      approval_agent =
        AiAgent.create!(
          name: "ModeratorApprovalAgent",
          system_prompt: "test",
          description: "test",
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          require_approval: true,
          tools: [["ChangeSiteSetting", nil, false]],
        )

      agent_class = approval_agent.class_instance
      test_bot_user = admin
      bot = described_class.as(test_bot_user, agent: agent_class.new, model: fake)
      tool =
        DiscourseAi::Agents::Tools::ChangeSiteSetting.new(
          { setting_name: "min_post_length", value: "42", reason: "Testing" },
          bot_user: test_bot_user,
          llm: bot.llm,
          context: DiscourseAi::Agents::BotContext.new(user: moderator),
        )

      result = nil
      expect { result = bot.send(:invoke_tool, tool, tool.context) { |*args| } }.not_to change {
        [AiToolAction.count, ReviewableAiToolAction.count]
      }

      expect(result[:status]).to eq("error")
      expect(result[:error]).to eq(
        I18n.t("discourse_ai.ai_bot.change_site_setting.errors.not_allowed"),
      )
      expect(SiteSetting.min_post_length).not_to eq(42)
    end

    it "rejects a secret site setting change before queueing it" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!

      approval_agent =
        AiAgent.create!(
          name: "SecretSettingApprovalAgent",
          system_prompt: "test",
          description: "test",
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          require_approval: true,
          tools: [["ChangeSiteSetting", nil, false]],
        )

      agent_class = approval_agent.class_instance
      test_bot_user = admin
      bot = described_class.as(test_bot_user, agent: agent_class.new, model: fake)
      secret_value = "new-discourse-connect-secret"
      tool =
        DiscourseAi::Agents::Tools::ChangeSiteSetting.new(
          { setting_name: "discourse_connect_secret", value: secret_value, reason: "Testing" },
          bot_user: test_bot_user,
          llm: bot.llm,
          context: DiscourseAi::Agents::BotContext.new(user: admin),
        )

      result = nil
      expect { result = bot.send(:invoke_tool, tool, tool.context) { |*args| } }.not_to change {
        [AiToolAction.count, ReviewableAiToolAction.count]
      }

      expect(result[:status]).to eq("error")
      expect(result[:error]).to eq(
        I18n.t(
          "discourse_ai.ai_bot.change_site_setting.errors.secret",
          setting_name: "discourse_connect_secret",
        ),
      )
      expect(result[:error]).not_to include(secret_value)
    end

    it "queues mandatory approval tools when require_approval is false" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!
      target_user = Fabricate(:user)
      mandatory_approval_agent =
        AiAgent.create!(
          name: "MandatoryApprovalAgent",
          system_prompt: "test",
          description: "test",
          allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
          require_approval: false,
          tools: %w[SuspendUser SilenceUser ChangeSiteSetting],
        )
      agent_class = mandatory_approval_agent.class_instance
      bot = described_class.as(admin, agent: agent_class.new, model: fake)
      context = DiscourseAi::Agents::BotContext.new(user: admin)
      tools = [
        DiscourseAi::Agents::Tools::SuspendUser.new(
          { username: target_user.username, duration_days: 3, reason: "Testing" },
          bot_user: admin,
          llm: bot.llm,
          context: context,
        ),
        DiscourseAi::Agents::Tools::SilenceUser.new(
          { username: target_user.username, duration_days: 3, reason: "Testing" },
          bot_user: admin,
          llm: bot.llm,
          context: context,
        ),
        DiscourseAi::Agents::Tools::ChangeSiteSetting.new(
          { setting_name: "min_post_length", value: "42", reason: "Testing" },
          bot_user: admin,
          llm: bot.llm,
          context: context,
        ),
      ]

      results = tools.map { |tool| bot.send(:invoke_tool, tool, context) { |*args| } }

      expect(results).to all(include(status: "pending_approval"))
      expect(target_user.reload).not_to be_suspended
      expect(SiteSetting.min_post_length).not_to eq(42)
      expect(ReviewableAiToolAction.count).to eq(3)
    end

    it "posts as the requester and records the staff member who approved if the source remains visible" do
      SiteSetting.suppress_secured_categories_from_admin = true
      Fabricate(:post, topic:)
      SiteSetting.auto_close_topics_post_count = topic.reload.posts_count + 1
      requester = Fabricate(:admin)
      record =
        Fabricate(
          :ai_agent,
          tools: ["CreatePost"],
          require_approval: true,
          allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
          allow_topic_mentions: true,
        )
      members = Fabricate(:group)
      members.add(requester)
      members.add(admin)
      source_topic = Fabricate(:topic, category: Fabricate(:private_category, group: members))
      source = Fabricate(:post, topic: source_topic, user: requester)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: requester,
          guardian: requester.guardian,
          post: source,
        )
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      reply = "A public reply written on behalf of the requester."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "create-post",
          name: "discourse_create_post",
          parameters: {
            topic_id: topic.id,
            raw: reply,
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.find_by!(topic: source.topic)
      members.remove(requester)
      expect(requester.guardian.can_see?(source.topic)).to eq(false)
      expect { approval.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(topic.posts.where(raw: reply)).not_to exist

      members.add(requester)
      expect(approval.reload.perform(admin, :approve)).to be_success
      expect(topic.posts.find_by!(raw: reply).user).to eq(requester)
      expect(topic.reload).to be_closed
      expect(approval.history.last).to have_attributes(status: "approved", created_by: admin)
    end

    it "keeps a restricted reply requested from chat out of other moderators' review queues" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      record = Fabricate(:ai_agent, tools: ["ReplyPrivateMessage"], require_approval: true)
      destination = Fabricate(:private_message_topic, user: admin, recipient: user)
      channel = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
      source = Fabricate(:chat_message, chat_channel: channel, user: admin)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          channel_id: channel.id,
          message_id: source.id,
        )
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "restricted-reply",
          name: "discourse_reply_private_message",
          parameters: {
            topic_id: destination.id,
            raw: "A reply for the private conversation.",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.sole
      expect(Reviewable.list_for(admin)).to exist(approval.id)
      other_moderator = Fabricate(:moderator)
      expect(Reviewable.list_for(other_moderator)).not_to exist(approval.id)

      shared_channel =
        Fabricate(:direct_message_channel, users: [admin, other_moderator, Discourse.system_user])
      shared_source = Fabricate(:chat_message, chat_channel: shared_channel, user: admin)
      shared_context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          channel_id: shared_channel.id,
          message_id: shared_source.id,
        )

      expect do
        DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
          agent_bot.reply(shared_context)
        end
      end.not_to change(ReviewableAiToolAction, :count)
    end

    it "shows the message that a group membership request will send" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      record = Fabricate(:ai_agent, tools: ["ManageGroupMembership"], require_approval: true)
      group = Fabricate(:group)
      group.add_owner(Fabricate(:user))
      group.update!(allow_membership_requests: true)
      channel = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
      source = Fabricate(:chat_message, chat_channel: channel, user: admin)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          channel_id: channel.id,
          message_id: source.id,
        )
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      reason = "I would like to maintain our release notes."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "group-request",
          name: "discourse_manage_group_membership",
          parameters: {
            group_id: group.id,
            action: "request",
            reason: "  #{reason}  ",
          },
        )
      previews = []

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context) { |data, _, type| previews << data if type == :chat_approval }
      end

      expect(previews.sole.fetch(:parameters)).to include(
        label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.group_membership_request_message"),
        value: reason,
      )
    end

    it "keeps proposals from a private chat out of other moderators' review queues" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      record = Fabricate(:ai_agent, tools: ["CreateTopic"], require_approval: true)
      category = Fabricate(:category)
      channel = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
      source = Fabricate(:chat_message, chat_channel: channel, user: admin)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          channel_id: channel.id,
          message_id: source.id,
        )
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "public-topic",
          name: "discourse_create_topic",
          parameters: {
            category_id: category.id,
            title: "A proposed public topic",
            raw: "An ordinary example of a proposed post.",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.sole
      expect(Reviewable.list_for(admin)).to exist(approval.id)
      expect(Reviewable.list_for(Fabricate(:moderator))).not_to exist(approval.id)
    end

    it "does not publish an approved whisper reply after its parent is deleted" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:admins]
      record =
        Fabricate(
          :ai_agent,
          tools: ["CreatePost"],
          require_approval: true,
          allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
          allow_personal_messages: true,
        )
      whisper = Fabricate(:post, topic:, post_type: Post.types[:whisper])
      conversation =
        Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
      source = Fabricate(:post, topic: conversation, user: admin)
      context = DiscourseAi::Agents::BotContext.new(user: admin, post: source)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      reply = "A proposed whisper reply."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "whisper-response",
          name: "discourse_create_post",
          parameters: {
            topic_id: topic.id,
            reply_to_post_number: whisper.post_number,
            raw: reply,
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end
      approval = ReviewableAiToolAction.sole
      whisper.trash!

      expect { approval.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(topic.posts.where(raw: reply)).not_to exist
      expect(approval.reload).to be_pending
    end

    it "does not publish a whisper reply proposal from a public conversation" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:admins]
      record = Fabricate(:ai_agent, tools: ["CreatePost"], require_approval: true)
      whisper = Fabricate(:post, topic:, post_type: Post.types[:whisper])
      source = Fabricate(:post, topic:, user: admin)
      context = DiscourseAi::Agents::BotContext.new(user: admin, post: source)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "whisper-response",
          name: "discourse_create_post",
          parameters: {
            topic_id: topic.id,
            reply_to_post_number: whisper.post_number,
            raw: "This reply is intended for the whisper audience.",
          },
        )

      expect do
        DiscourseAi::Completions::Llm.with_prepared_responses([call, "No approval was created."]) do
          agent_bot.reply(context)
        end
      end.not_to change(ReviewableAiToolAction, :count)
    end

    it "keeps a new topic for a restricted category out of other moderators' review queues" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      record = Fabricate(:ai_agent, tools: ["CreateTopic"], require_approval: true)
      category = Fabricate(:private_category, group: Fabricate(:group))
      channel = Fabricate(:direct_message_channel, users: [admin, Discourse.system_user])
      source = Fabricate(:chat_message, chat_channel: channel, user: admin)
      context =
        DiscourseAi::Agents::BotContext.new(
          user: admin,
          channel_id: channel.id,
          message_id: source.id,
        )
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "restricted-topic",
          name: "discourse_create_topic",
          parameters: {
            category_id: category.id,
            title: "A topic for the restricted category",
            raw: "A proposed first post for the restricted category.",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.sole
      expect(Reviewable.list_for(admin)).to exist(approval.id)
      expect(Reviewable.list_for(Fabricate(:moderator))).not_to exist(approval.id)
    end

    it "keeps a reply to a shared draft out of other reviewers' queues" do
      Fabricate(:shared_draft, topic:)
      record = Fabricate(:ai_agent, tools: ["CreatePost"], require_approval: true)
      conversation =
        Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
      source = Fabricate(:post, topic: conversation, user: admin)
      context = DiscourseAi::Agents::BotContext.new(user: admin, post: source)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "shared-draft-reply",
          name: "discourse_create_post",
          parameters: {
            topic_id: topic.id,
            raw: "A reply to a shared draft.",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.find_by!(topic: conversation)
      expect(Reviewable.list_for(admin)).to exist(approval.id)
      expect(Reviewable.list_for(Fabricate(:admin))).not_to exist(approval.id)
    end

    it "keeps a personal message approval visible to the requesting staff member only" do
      record =
        Fabricate(
          :ai_agent,
          tools: ["CreatePrivateMessage"],
          allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
          allow_personal_messages: true,
        )
      conversation =
        Fabricate(:private_message_topic, user: admin, recipient: Discourse.system_user)
      source = Fabricate(:post, topic: conversation, user: admin, post_number: 1)
      context =
        DiscourseAi::Agents::BotContext.new(user: admin, guardian: admin.guardian, post: source)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "create-pm",
          name: "discourse_create_private_message",
          parameters: {
            title: "A proposed personal message",
            raw: "A personal message which requires approval.",
            usernames: [user.username],
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.find_by!(topic: conversation)
      expect(Reviewable.viewable_by(admin)).to exist(approval.id)
      expect(Reviewable.viewable_by(Fabricate(:admin), preload: false)).not_to exist(approval.id)
      expect(Topic.where(title: "A proposed personal message")).to be_empty
      group = Fabricate(:group)
      SiteSetting.ai_bot_allowed_groups = group.id.to_s
      expect { approval.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(approval.reload).to be_pending
      expect(Topic.where(title: "A proposed personal message")).to be_empty

      group.add(admin)
      expect(approval.perform(admin, :approve)).to be_success
      expect(Topic.find_by!(title: "A proposed personal message").user).to eq(admin)
    end

    it "declines a personal message proposal when the requester cannot review it" do
      record = Fabricate(:ai_agent, tools: ["SuspendUser"], require_approval: true)
      source = Fabricate(:private_message_post, user:, recipient: Discourse.system_user)
      context = DiscourseAi::Agents::BotContext.new(user:, post: source)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      target_user = Fabricate(:user)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "suspend",
          name: "suspend_user",
          parameters: {
            username: target_user.username,
            duration_days: 3,
            reason: "Spam",
          },
        )

      expect do
        DiscourseAi::Completions::Llm.with_prepared_responses([call, "Request declined."]) do
          agent_bot.reply(context)
        end
      end.not_to change(ReviewableAiToolAction, :count)
    end

    it "lets a moderator already in a chat DM review a member's moderation proposal" do
      SiteSetting.chat_enabled = true
      staff = Fabricate(:moderator)
      record = Fabricate(:ai_agent, tools: ["SuspendUser"], require_approval: true)
      channel = Fabricate(:direct_message_channel, users: [user, staff, Discourse.system_user])
      source = Fabricate(:chat_message, chat_channel: channel, user:)
      context =
        DiscourseAi::Agents::BotContext.new(user:, message_id: source.id, channel_id: channel.id)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      target_user = Fabricate(:user)
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "suspend",
          name: "suspend_user",
          parameters: {
            username: target_user.username,
            duration_days: 3,
            reason: "Spam",
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting review."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.sole
      later_moderator = Fabricate(:moderator)
      channel.chatable.users << later_moderator
      expect(Reviewable.viewable_by(later_moderator, preload: false)).not_to exist(approval.id)
      expect(Reviewable.viewable_by(staff, preload: false)).to exist(approval.id)
    end

    it "approves a streamed write authorized by the system API user" do
      requester = Fabricate(:moderator)
      SiteSetting.ai_bot_allowed_groups = Group::AUTO_GROUPS[:admins].to_s
      record =
        Fabricate(
          :ai_agent,
          tools: ["CreatePost"],
          require_approval: true,
          allowed_group_ids: [Group::AUTO_GROUPS[:admins]],
          allow_personal_messages: false,
        )
      record.create_user!
      reply = "A public reply proposed through the streaming API."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "streamed-reply",
          name: "discourse_create_post",
          parameters: {
            topic_id: topic.id,
            raw: reply,
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses(
        [call, "Awaiting approval.", "Proposed public reply"],
      ) do
        DiscourseAi::AiBot::ResponseHttpStreamer.stream_standard_reply(
          io: StringIO.new,
          agent: record,
          llm_model: fake,
          user: requester,
          topic: nil,
          query: "Please propose a public reply.",
          custom_instructions: nil,
          current_user: Discourse.system_user,
        )
      end

      approval = ReviewableAiToolAction.sole
      expect(approval.perform(requester, :approve)).to be_success
      expect(topic.posts.find_by!(raw: reply).user).to eq(requester)
    end

    it "closes a personal message at its post limit after an approved reply" do
      record =
        Fabricate(
          :ai_agent,
          tools: ["ReplyPrivateMessage"],
          allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
          allow_personal_messages: true,
        )
      source =
        PostCreator.create!(
          admin,
          title: "A personal message for an approved reply",
          raw: "The first post in the personal message.",
          archetype: Archetype.private_message,
          target_usernames: user.username,
        )
      conversation = source.topic
      SiteSetting.auto_close_messages_post_count = conversation.posts_count + 1
      request = Fabricate(:private_message_post, user: admin, recipient: Discourse.system_user)
      context = DiscourseAi::Agents::BotContext.new(user: admin, post: request)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      reply = "A personal message reply that reaches the post limit."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "reply-pm",
          name: "discourse_reply_private_message",
          parameters: {
            topic_id: conversation.id,
            raw: reply,
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      expect(
        ReviewableAiToolAction.find_by!(topic: request.topic).perform(admin, :approve),
      ).to be_success
      expect(conversation.reload).to be_closed
      expect(conversation.posts.find_by!(raw: reply).user).to eq(admin)
    end

    it "does not publish an approved reply to a deleted PM whisper" do
      record =
        Fabricate(
          :ai_agent,
          tools: ["ReplyPrivateMessage"],
          allowed_group_ids: [Group::AUTO_GROUPS[:everyone]],
          allow_personal_messages: true,
        )
      source =
        PostCreator.create!(
          admin,
          title: "A personal message for an approved reply",
          raw: "The first post in the personal message.",
          archetype: Archetype.private_message,
          target_usernames: user.username,
        )
      conversation = source.topic
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:admins]
      parent = Fabricate(:post, topic: conversation, post_type: Post.types[:whisper])
      request = Fabricate(:private_message_post, user: admin, recipient: Discourse.system_user)
      context = DiscourseAi::Agents::BotContext.new(user: admin, post: request)
      agent_bot = described_class.new(Discourse.system_user, record.class_instance.new, fake)
      reply = "A reply intended only for readers of the whisper."
      call =
        DiscourseAi::Completions::ToolCall.new(
          id: "reply-pm",
          name: "discourse_reply_private_message",
          parameters: {
            topic_id: conversation.id,
            raw: reply,
            reply_to_post_number: parent.post_number,
          },
        )

      DiscourseAi::Completions::Llm.with_prepared_responses([call, "Awaiting approval."]) do
        agent_bot.reply(context)
      end

      approval = ReviewableAiToolAction.find_by!(topic: request.topic)
      parent.trash!

      expect { approval.perform(admin, :approve) }.to raise_error(Discourse::InvalidAccess)
      expect(conversation.posts.where(raw: reply)).not_to exist
    end

    it "executes immediately when require_approval is false" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!

      AiAgent.create!(
        name: "NoApprovalAgent",
        system_prompt: "test",
        description: "test",
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        require_approval: false,
      )

      agent_class = DiscourseAi::Agents::Agent.find_by(user: admin, name: "NoApprovalAgent")
      test_bot_user = admin
      bot = described_class.as(test_bot_user, agent: agent_class.new, model: fake)

      tool =
        DiscourseAi::Agents::Tools::CloseTopic.new(
          { topic_id: topic.id, closed: true, reason: "Off-topic" },
          bot_user: test_bot_user,
          llm: bot.llm,
        )

      context = DiscourseAi::Agents::BotContext.new(messages: [])

      result = bot.send(:invoke_tool, tool, context) { |*args| }

      expect(result[:status]).to eq("success")
      expect(topic.reload.closed).to eq(true)
      expect(ReviewableAiToolAction.count).to eq(0)
    end

    it "does not create a reviewable when the tool's args are invalid" do
      toggle_enabled_bots(bots: [fake])
      Group.refresh_automatic_groups!

      failing_precheck_tool_class =
        Class.new(DiscourseAi::Agents::Tools::CloseTopic) do
          def validation_error
            error_response("nope")
          end
        end

      AiAgent.create!(
        name: "PrecheckAgent",
        system_prompt: "test",
        description: "test",
        allowed_group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
        require_approval: true,
      )

      agent_class = DiscourseAi::Agents::Agent.find_by(user: admin, name: "PrecheckAgent")
      test_bot_user = admin
      bot = described_class.as(test_bot_user, agent: agent_class.new, model: fake)

      tool =
        failing_precheck_tool_class.new(
          { topic_id: topic.id, closed: true, reason: "Off-topic" },
          bot_user: test_bot_user,
          llm: bot.llm,
        )

      context = DiscourseAi::Agents::BotContext.new(messages: [])

      result = bot.send(:invoke_tool, tool, context) { |*args| }

      expect(result[:status]).to eq("error")
      expect(topic.reload.closed).to eq(false)
      expect(AiToolAction.count).to eq(0)
      expect(ReviewableAiToolAction.count).to eq(0)
    end
  end
end
