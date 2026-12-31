# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::Dialects::OpenAiResponses do
  fab!(:llm_model) { Fabricate(:llm_model, url: "https://api.openai.com/v1/responses") }

  before { enable_current_plugin }

  describe "#max_prompt_tokens" do
    let(:prompt) { DiscourseAi::Completions::Prompt.new("Summarize this topic") }

    it "respects the separate GPT-6 input limit with a small output reservation" do
      %w[gpt-6.2-sol gpt-6-luna gpt-6.3-astra].each do |name|
        llm_model.update!(name:, max_prompt_tokens: 1_050_000)
        dialect = described_class.new(prompt, llm_model, opts: { max_tokens: 1000 })

        expect(dialect.max_prompt_tokens).to eq(922_000 - 50)
      end
    end

    it "reserves output within a smaller configured context window" do
      llm_model.update!(name: "gpt-6.2-sol", max_prompt_tokens: 200_000)
      dialect = described_class.new(prompt, llm_model, opts: { reserved_output_tokens: 20_000 })

      expect(dialect.max_prompt_tokens).to eq(180_000 - 50)
    end
  end

  describe "#tools" do
    it "makes optional built-in tool parameters nullable in strict mode" do
      prompt =
        DiscourseAi::Completions::Prompt.new(
          tools: [DiscourseAi::Agents::Tools::MovePosts.signature],
        )

      tool = described_class.new(prompt, llm_model).tools.sole
      schema = tool.fetch(:parameters)
      properties = schema.fetch(:properties)

      expect(tool).to include(strict: true)
      expect(schema).to include(additionalProperties: false, required: properties.keys)
      expect(properties.transform_values { |property| property[:type] }).to eq(
        "topic_id" => :integer,
        "post_ids" => :array,
        "destination_topic_id" => %i[integer null],
        "new_title" => %i[string null],
        "category_id" => %i[integer null],
        "reason" => :string,
      )
    end

    it "allows null for an optional enum without changing an explicit JSON schema" do
      schema = { type: "object", additionalProperties: { type: "string" } }
      prompt =
        DiscourseAi::Completions::Prompt.new(
          tools: [
            {
              name: "choose_color",
              description: "Choose a color",
              parameters: [
                { name: "color", description: "The color", type: "string", enum: %w[red blue] },
              ],
            },
            { name: "custom", description: "A custom tool", json_schema: schema },
          ],
        )

      generated, custom = described_class.new(prompt, llm_model).tools
      expect(generated.dig(:parameters, :properties, "color")).to include(
        type: %i[string null],
        enum: ["red", "blue", nil],
      )
      expect(custom).not_to have_key(:strict)
      expect(custom[:parameters]).to eq(schema)
    end
  end

  describe "#translate" do
    it "does not forward a user message name to the responses API" do
      prompt = DiscourseAi::Completions::Prompt.new("You are a bot")
      prompt.push(type: :user, id: "user_1", content: "Hello there")

      dialect = described_class.new(prompt, llm_model)
      translated = dialect.translate

      user_message = translated.find { |msg| msg[:role] == "user" }

      expect(user_message).to be_present
      expect(user_message).not_to have_key(:name)
      expect(user_message[:content]).to eq([{ type: "input_text", text: "user_1: Hello there" }])
    end

    it "preserves encrypted reasoning before tool calls" do
      prompt = DiscourseAi::Completions::Prompt.new("You are a bot")
      prompt.push(type: :user, content: "Please run the tool")
      prompt.push(
        type: :tool_call,
        id: "call_1",
        name: "echo",
        content: { arguments: { string: "hello" } }.to_json,
        provider_data: {
          open_ai_responses: {
            id: "fc_1",
            call_id: "call_1",
          },
        },
        thinking: "summary",
        thinking_provider_info: {
          open_ai_responses: {
            reasoning_id: "rs_1",
            encrypted_content: "ENC",
          },
        },
      )

      dialect = described_class.new(prompt, llm_model)
      translated = dialect.translate

      reasoning_index = translated.index { |msg| msg[:type] == "reasoning" }
      function_call_index = translated.index { |msg| msg[:type] == "function_call" }

      expect(reasoning_index).to be_present
      expect(function_call_index).to be_present
      expect(reasoning_index).to be < function_call_index

      expect(translated[reasoning_index]).to include(
        type: "reasoning",
        id: "rs_1",
        encrypted_content: "ENC",
      )
      expect(translated[function_call_index]).to include(
        type: "function_call",
        id: "fc_1",
        call_id: "call_1",
        name: "echo",
      )
    end

    it "preserves next_message_phase on assistant messages without emitting empty reasoning nodes" do
      prompt = DiscourseAi::Completions::Prompt.new("You are a bot")
      prompt.push(type: :user, content: "Answer")
      prompt.push(
        type: :model,
        content: "Final answer",
        thinking_provider_info: {
          open_ai_responses: {
            next_message_id: "msg_2",
            next_message_phase: "final_answer",
          },
        },
      )

      translated = described_class.new(prompt, llm_model).translate

      expect(translated.drop(2)).to eq(
        [
          {
            role: "assistant",
            id: "msg_2",
            phase: "final_answer",
            content: [{ type: "output_text", text: "Final answer" }],
          },
        ],
      )
    end

    it "replays Responses API output items for native web search" do
      output_items = [
        {
          id: "ws_1",
          type: "web_search_call",
          status: "completed",
          action: {
            type: "search",
            queries: ["Hacker News homepage"],
            query: "Hacker News homepage",
          },
        },
        {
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
        },
      ]
      prompt = DiscourseAi::Completions::Prompt.new("You are a bot")
      prompt.push(type: :user, content: "Search")
      prompt.push(
        type: :model,
        content: "HN summary",
        thinking: "Web search: Hacker News homepage",
        thinking_provider_info: {
          open_ai_responses: {
            output_items: output_items,
          },
        },
      )

      translated = described_class.new(prompt, llm_model).translate

      expect(translated).to include(*output_items)
    end

    it "renders converted document uploads as input_text parts" do
      llm_model.update!(allowed_attachment_types: ["docx"])
      converted_text = "Uploaded document: sample.docx (13 Bytes)\n\nConverted text"
      prompt =
        DiscourseAi::Completions::Prompt.new(
          nil,
          messages: [{ type: :user, content: ["Read this: ", { upload_id: 123 }] }],
        )

      allow(DiscourseAi::Completions::UploadEncoder).to receive(:encode).and_return(
        [
          {
            kind: :document,
            filename: "sample.docx",
            mime_type: "text/plain",
            text: converted_text,
            converted_from: "docx",
          },
        ],
      )

      translated = described_class.new(prompt, llm_model).translate
      user_message = translated.find { |msg| msg[:role] == "user" }

      expect(user_message[:content]).to eq(
        [{ type: "input_text", text: "Read this: " }, { type: "input_text", text: converted_text }],
      )
      expect(user_message[:content]).not_to include(hash_including(type: "input_file"))
    end
  end
end
