# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::OpenAiResponsesMessageProcessor do
  describe "message phases" do
    let(:reasoning) { { type: "reasoning", id: "rs_1", encrypted_content: "first", summary: [] } }
    let(:commentary) do
      {
        type: "message",
        id: "msg_1",
        phase: "commentary",
        content: [{ type: "output_text", text: "Searching" }],
      }
    end
    let(:search) do
      { type: "web_search_call", id: "ws_1", action: { type: "search", query: "Discourse" } }
    end
    let(:call) do
      {
        type: "function_call",
        id: "fc_1",
        call_id: "call_1",
        name: "lookup",
        arguments: '{"q":"one"}',
      }
    end
    let(:second_call) { call.merge(id: "fc_2", call_id: "call_2", arguments: '{"q":"two"}') }

    it "keeps commentary out of non-streamed text without losing native replay or literal braces" do
      processor = described_class.new(output_thinking: true)
      output = [
        {
          type: "message",
          phase: "commentary",
          content: [{ type: "output_text", text: "Searching" }],
        },
        { type: "web_search_call", id: "ws_1" },
        { type: "message", phase: "final_answer", content: [{ type: "output_text", text: "{}" }] },
      ]

      result = processor.process_message(output: output)

      expect(result.grep(String)).to eq(["{}"])
      expect(result.first.provider_info.dig(:open_ai_responses, :output_items)).to eq(output)
    end

    it "keeps the ordered prefix on the first call even when not emitting thinking" do
      prefix = [
        reasoning,
        commentary,
        search,
        reasoning.merge(id: "rs_2", encrypted_content: "second"),
      ]
      result = described_class.new.process_message(output: [*prefix, call, second_call])

      expect(result.map(&:id)).to eq(%w[call_1 call_2])
      expect(result.first.provider_data.dig(:open_ai_responses, :preceding_items)).to eq(prefix)
      expect(result.last.provider_data.dig(:open_ai_responses, :preceding_items)).to be_nil
    end

    it "uses the completed search sources and keeps partial progress separate from executable calls" do
      processor = described_class.new(partial_tool_calls: true)
      completed_search =
        search.deep_merge(action: { sources: [{ url: "https://meta.discourse.org" }] })
      processor.process_streamed_message(type: "response.output_item.done", item: search)
      [call, second_call].each do |item|
        processor.process_streamed_message(
          type: "response.output_item.added",
          item: item.merge(arguments: ""),
        )
        progress =
          processor.process_streamed_message(
            type: "response.function_call_arguments.delta",
            delta: item[:arguments],
          )
        expect(progress).to be_partial
        expect(
          processor.process_streamed_message(type: "response.output_item.done", item: item),
        ).to be_nil
      end
      calls =
        processor.process_streamed_message(
          type: "response.completed",
          response: {
            output: [completed_search, call, second_call],
          },
        )
      expect(calls.map(&:parameters)).to eq([{ q: "one" }, { q: "two" }])
      expect(calls).to all(have_attributes(partial?: false))
      expect(calls.first.provider_data.dig(:open_ai_responses, :preceding_items)).to eq(
        [completed_search],
      )
      expect(calls.last.provider_data.dig(:open_ai_responses, :preceding_items)).to be_nil
      expect(processor.finish).to be_empty
    end

    it "preserves phases for replay even when only the added events include them" do
      final =
        commentary.merge(
          id: "msg_2",
          phase: "final_answer",
          content: [{ type: "output_text", text: "Answer" }],
        )
      output = [commentary, final]
      result = described_class.new(output_thinking: true).process_message(output: output)
      expect(result.grep(String)).to eq(["Answer"])
      expect(result.last.provider_info.dig(:open_ai_responses, :output_items)).to eq(output)

      processor = described_class.new(output_thinking: true)
      output.each do |item|
        processor.process_streamed_message(
          type: "response.output_item.added",
          item: item.merge(content: []),
        )
        processor.process_streamed_message(
          type: "response.output_item.done",
          item: item.except(:phase),
        )
      end
      processor.process_streamed_message(
        type: "response.completed",
        response: {
          output: output.map { |item| item.except(:phase) },
        },
      )
      expect(processor.finish.sole.provider_info.dig(:open_ai_responses, :output_items)).to eq(
        output,
      )
    end

    it "filters streamed commentary by item ID or index while preserving final and legacy text" do
      processor = described_class.new
      processor.process_streamed_message(
        type: "response.output_item.added",
        output_index: 0,
        item: {
          type: "message",
          id: "progress",
          phase: "commentary",
        },
      )
      delta = { type: "response.output_text.delta", delta: "{}" }
      expect(processor.process_streamed_message(**delta, item_id: "progress")).to be_nil
      expect(processor.process_streamed_message(**delta, output_index: 0)).to be_nil
      processor.process_streamed_message(
        type: "response.output_item.added",
        output_index: 1,
        item: {
          type: "message",
          id: "answer",
          phase: "final_answer",
        },
      )
      expect(processor.process_streamed_message(**delta, item_id: "answer")).to eq("{}")
      expect(processor.process_streamed_message(delta)).to eq("{}")
    end

    it "does not execute incomplete items or calls from failed or incomplete responses" do
      unfinished = call.merge(status: "incomplete", arguments: '{"q":')
      processor = described_class.new(output_thinking: true)
      expect(processor.process_message(status: "completed", output: [unfinished])).to be_empty
      %w[failed incomplete].each do |status|
        expect(processor.process_message(status: status, output: [call, unfinished])).to be_empty
      end

      processor = described_class.new
      processor.process_streamed_message(type: "response.output_item.done", item: unfinished)
      expect(processor.process_streamed_message(type: "response.completed")).to be_nil
      expect(processor.finish).to be_empty
    end
  end

  describe "completion metadata" do
    it "captures non-streaming incomplete response metadata" do
      processor = described_class.new
      response = {
        status: "incomplete",
        incomplete_details: {
          reason: "max_output_tokens",
        },
        usage: {
          input_tokens: 10,
          output_tokens: 5,
          output_tokens_details: {
            reasoning_tokens: 5,
          },
        },
      }
      processor.process_message(response)
      expect(processor).to have_attributes(
        incomplete?: true,
        stop_reason: "max_output_tokens",
        output_limit_reached: true,
        reasoning_tokens: 5,
      )
    end

    it "captures streamed incomplete response metadata" do
      processor = described_class.new
      response = {
        status: "incomplete",
        incomplete_details: {
          reason: "max_output_tokens",
        },
        usage: {
          input_tokens: 10,
          output_tokens: 5,
          output_tokens_details: {
            reasoning_tokens: 5,
          },
        },
      }
      processor.process_streamed_message(type: "response.incomplete", response: response)
      expect(processor).to have_attributes(
        incomplete?: true,
        stop_reason: "max_output_tokens",
        output_limit_reached: true,
        reasoning_tokens: 5,
      )
    end

    it "captures incomplete metadata without replaying pending calls or terminal native output items" do
      processor = described_class.new(output_thinking: true)
      processor.process_streamed_message(
        type: "response.output_item.done",
        item: {
          type: "web_search_call",
          id: "ws_1",
          action: {
            type: "search",
            query: "Query",
          },
        },
      )
      processor.process_streamed_message(
        type: "response.output_item.added",
        item: {
          type: "function_call",
          id: "fc_1",
          call_id: "call_1",
          name: "lookup",
          status: "in_progress",
          arguments: "",
        },
      )
      processor.process_streamed_message(
        type: "response.incomplete",
        response: {
          status: "incomplete",
          incomplete_details: {
            reason: "max_messages",
          },
          output: [
            { type: "web_search_call", id: "ws_1", action: { type: "search", query: "Query" } },
          ],
          usage: {
            input_tokens: 10,
            output_tokens: 5,
            output_tokens_details: {
              reasoning_tokens: 5,
            },
          },
        },
      )
      expect(processor.finish).to eq([])
      expect(processor).to have_attributes(
        incomplete?: true,
        stop_reason: "max_messages",
        output_limit_reached: true,
        reasoning_tokens: 5,
      )
    end

    it "does not execute pending calls or replay output after a streamed failure" do
      processor = described_class.new(output_thinking: true)
      processor.process_streamed_message(
        type: "response.output_item.done",
        item: {
          type: "web_search_call",
          id: "ws_1",
        },
      )
      processor.process_streamed_message(type: "response.failed", response: { status: "failed" })
      expect(processor.finish).to be_empty
      expect(processor).to have_attributes(
        incomplete?: true,
        stop_reason: "failed",
        output_limit_reached: false,
      )
    end

    it "treats a standalone stream error as terminal" do
      processor = described_class.new
      processor.process_streamed_message(type: "error", code: "server_error")
      expect(
        processor.process_streamed_message(type: "response.output_text.delta", delta: "late"),
      ).to be_nil
      expect(processor).to have_attributes(incomplete?: true, stop_reason: "failed")
    end

    it "updates usage on completion and distinguishes zero from missing reasoning usage" do
      processor = described_class.new
      processor.process_streamed_message(
        type: "response.created",
        response: {
          usage: {
            input_tokens: 10,
            output_tokens: 0,
          },
        },
      )
      expect(processor.reasoning_tokens).to be_nil
      processor.process_streamed_message(
        type: "response.completed",
        response: {
          status: "completed",
          usage: {
            input_tokens: 12,
            output_tokens: 8,
            output_tokens_details: {
              reasoning_tokens: 0,
            },
          },
        },
      )
      expect(processor).to have_attributes(
        incomplete?: false,
        stop_reason: "completed",
        output_limit_reached: false,
        completion_tokens: 8,
        reasoning_tokens: 0,
      )
      processor.process_message(
        status: "incomplete",
        incomplete_details: {
          reason: "content_filter",
        },
      )
      expect(processor).to have_attributes(
        incomplete?: true,
        stop_reason: "content_filter",
        output_limit_reached: false,
      )
    end
  end

  describe "native web tool activity" do
    it "emits a thinking item for streamed web search calls" do
      processor = described_class.new(output_thinking: true)

      streamed_web_search_item = {
        id: "ws_1",
        type: "web_search_call",
        status: "completed",
        action: {
          type: "search",
          queries: ["Hacker News homepage"],
          query: "Hacker News homepage",
        },
      }
      completed_web_search_item = {
        **streamed_web_search_item,
        action: {
          **streamed_web_search_item[:action],
          sources: [
            { type: "url_citation", url: "https://news.ycombinator.com", title: "Hacker News" },
          ],
        },
      }
      result =
        processor.process_streamed_message(
          type: "response.output_item.done",
          item: streamed_web_search_item,
        )

      message_item = {
        id: "msg_1",
        type: "message",
        role: "assistant",
        content: [
          {
            type: "output_text",
            text: "HN summary",
            annotations: [
              { type: "url_citation", url: "https://news.ycombinator.com", title: "Hacker News" },
            ],
          },
        ],
      }
      processor.process_streamed_message(type: "response.output_item.done", item: message_item)
      processor.process_streamed_message(
        type: "response.completed",
        response: {
          output: [completed_web_search_item, message_item],
        },
      )

      provider_result = processor.finish.last

      expect(result).to be_a(DiscourseAi::Completions::Thinking)
      expect(result.message).to eq("Web search: Hacker News homepage")
      expect(result.provider_info).to eq({})
      expect(result).not_to be_partial
      expect(provider_result.provider_info.dig(:open_ai_responses, :output_items)).to eq(
        [completed_web_search_item, message_item],
      )
    end

    it "emits a thinking item for non-streamed web search calls" do
      processor = described_class.new(output_thinking: true)

      output_items = [
        {
          id: "ws_1",
          type: "web_search_call",
          status: "completed",
          action: {
            type: "search",
            query: "Hacker News homepage",
          },
        },
        { id: "msg_1", type: "message", content: [{ type: "output_text", text: "HN summary" }] },
      ]
      result = processor.process_message(output: output_items)

      expect(result.first).to be_a(DiscourseAi::Completions::Thinking)
      expect(result.first.message).to eq("Web search: Hacker News homepage")
      expect(result.first.provider_info.dig(:open_ai_responses, :output_items)).to eq(output_items)
      expect(result.last).to eq("HN summary")
    end
  end

  describe "usage" do
    it "separates uncached, cache-read, and cache-write input tokens" do
      processor = described_class.new

      processor.process_message(
        output: [],
        usage: {
          input_tokens: 2_006,
          output_tokens: 300,
          input_tokens_details: {
            cached_tokens: 1_920,
            cache_write_tokens: 64,
          },
        },
      )

      expect(processor.prompt_tokens).to eq(22)
      expect(processor.completion_tokens).to eq(300)
      expect(processor.cache_read_tokens).to eq(1_920)
      expect(processor.cache_write_tokens).to eq(64)
    end
  end
end
