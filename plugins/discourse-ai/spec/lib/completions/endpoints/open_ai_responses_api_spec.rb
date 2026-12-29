# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::Endpoints::OpenAiResponses do
  subject(:endpoint) { described_class.new(model) }

  fab!(:model) do
    Fabricate(:llm_model, provider: "open_ai", url: "https://api.openai.com/v1/responses")
  end

  it "uses total Responses output once including invisible reasoning and tool arguments" do
    response = {
      output: [
        { type: "reasoning", id: "reason", encrypted_content: "opaque" * 1000, summary: [] },
        {
          type: "function_call",
          id: "function",
          call_id: "call",
          name: "echo",
          arguments: '{"string":"result"}',
        },
      ],
      usage: {
        input_tokens: 150_000,
        output_tokens: 120,
        input_tokens_details: {
          cached_tokens: 0,
        },
        output_tokens_details: {
          reasoning_tokens: 100,
        },
      },
    }
    stub_request(:post, model.url).to_return(body: response.to_json)
    execution =
      DiscourseAi::Completions::ExecutionContext.new(
        work_budget: DiscourseAi::Completions::TurnWorkBudget.new(limit: 4000),
      )
    model.to_llm.generate(
      "Read",
      user: Discourse.system_user,
      output_thinking: true,
      execution_context: execution,
    )
    expect(execution.work_budget.used).to eq(120)
    expect(AiApiAuditLog.last.response_tokens).to eq(120)
  end

  let(:prompt_with_tools) do
    prompt = DiscourseAi::Completions::Prompt.new("echo: Hello")
    prompt.tools = [
      DiscourseAi::Completions::ToolDefinition.new(
        name: "echo",
        description: "Used for testing of llms, will echo the param given to it",
        parameters: [
          DiscourseAi::Completions::ToolDefinition::ParameterDefinition.from_hash(
            { name: "string", description: "string to echo", type: :string, required: true },
          ),
        ],
      ),
    ]
    prompt
  end

  before { enable_current_plugin }

  it "does not report an interrupted stream when the user cancels after the first text" do
    cancel = DiscourseAi::Completions::CancelManager.new
    delta = { type: "response.output_text.delta", delta: "Hello" }
    stub_request(:post, model.url).to_return(body: "data: #{delta.to_json}\n\n")
    interruptions = []

    model
      .to_llm
      .generate(
        "Read",
        user: Discourse.system_user,
        cancel_manager: cancel,
        on_incomplete: ->(reason) { interruptions << reason },
      ) { |text| cancel.cancel! }

    expect(cancel).to be_cancelled
    expect(interruptions).to be_empty
    expect(AiApiAuditLog.last).to have_attributes(stop_reason: nil, completion_state: nil)
  end

  it "can retain thinking tokens during streaming completions" do
    response_payload = <<~TEXT
      event: response.created
      data: {"type":"response.created","sequence_number":0,"response":{"id":"resp_0e7bcfab8fc907240069152d0ff4cc819281594994abcec45f","object":"response","created_at":1762995472,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":128000,"max_tool_calls":null,"model":"gpt-5-mini-2025-08-07","output":[],"parallel_tool_calls":true,"previous_response_id":null,"prompt_cache_key":null,"prompt_cache_retention":null,"reasoning":{"effort":"low","summary":"detailed"},"safety_identifier":null,"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"},"verbosity":"medium"},"tool_choice":"auto","tools":[],"top_logprobs":0,"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.in_progress
      data: {"type":"response.in_progress","sequence_number":1,"response":{"id":"resp_0e7bcfab8fc907240069152d0ff4cc819281594994abcec45f","object":"response","created_at":1762995472,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":128000,"max_tool_calls":null,"model":"gpt-5-mini-2025-08-07","output":[],"parallel_tool_calls":true,"previous_response_id":null,"prompt_cache_key":null,"prompt_cache_retention":null,"reasoning":{"effort":"low","summary":"detailed"},"safety_identifier":null,"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"},"verbosity":"medium"},"tool_choice":"auto","tools":[],"top_logprobs":0,"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.output_item.added
      data: {"type":"response.output_item.added","sequence_number":2,"output_index":0,"item":{"id":"rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25","type":"reasoning","encrypted_content":"ABC","summary":[]}}

      event: response.reasoning_summary_part.added
data: {"type":"response.reasoning_summary_part.added","sequence_number":3,"item_id":"rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25","output_index":0,"summary_index":0,"part":{"type":"summary_text","text":""}}

      event: response.reasoning_summary_text.delta
      data: {"type":"response.reasoning_summary_text.delta","sequence_number":4,"item_id":"rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25","output_index":0,"summary_index":0,"delta":"**Craft","obfuscation":"pvmKQ7xIR"}

      event: response.reasoning_summary_text.delta
      data: {"type":"response.reasoning_summary_text.delta","sequence_number":5,"item_id":"rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25","output_index":0,"summary_index":0,"delta":"ing","obfuscation":"pvmKQ7xIR"}

      event: response.output_item.done
      data: {"type":"response.output_item.done","sequence_number":3,"output_index":0,"item":{"id":"rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25","type":"reasoning","encrypted_content": "ABC","summary":[{"type":"summary_text","text":"**Crafting"}]}}

      event: response.output_item.added
      data: {"type":"response.output_item.added","sequence_number":4,"output_index":1,"item":{"id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","type":"message","status":"in_progress","content":[],"role":"assistant"}}

      event: response.content_part.added
      data: {"type":"response.content_part.added","sequence_number":5,"item_id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","output_index":1,"content_index":0,"part":{"type":"output_text","annotations":[],"logprobs":[],"text":""}}

      event: response.output_text.delta
      data: {"type":"response.output_text.delta","sequence_number":6,"item_id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","output_index":1,"content_index":0,"delta":"hello","logprobs":[],"obfuscation":"UYDTgfVef9F"}

      event: response.output_text.done
      data: {"type":"response.output_text.done","sequence_number":7,"item_id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","output_index":1,"content_index":0,"text":"hello","logprobs":[]}

      event: response.content_part.done
      data: {"type":"response.content_part.done","sequence_number":8,"item_id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","output_index":1,"content_index":0,"part":{"type":"output_text","annotations":[],"logprobs":[],"text":"hello"}}

      event: response.output_item.done
      data: {"type":"response.output_item.done","sequence_number":9,"output_index":1,"item":{"id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","type":"message","status":"completed","content":[{"type":"output_text","annotations":[],"logprobs":[],"text":"hello"}],"role":"assistant"}}

      event: response.completed
      data: {"type":"response.completed","sequence_number":10,"response":{"id":"resp_0e7bcfab8fc907240069152d0ff4cc819281594994abcec45f","object":"response","created_at":1762995472,"status":"completed","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":128000,"max_tool_calls":null,"model":"gpt-5-mini-2025-08-07","output":[{"id":"rs_0e7bcfab8fc907240069152d106c1c8192b415643fda2103a5","type":"reasoning","encrypted_content":"ABC","summary":[]},{"id":"msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba","type":"message","status":"completed","content":[{"type":"output_text","annotations":[],"logprobs":[],"text":"hello"}],"role":"assistant"}],"parallel_tool_calls":true,"previous_response_id":null,"prompt_cache_key":null,"prompt_cache_retention":null,"reasoning":{"effort":"low","summary":"detailed"},"safety_identifier":null,"service_tier":"default","store":true,"temperature":1.0,"text":{"format":{"type":"text"},"verbosity":"medium"},"tool_choice":"auto","tools":[],"top_logprobs":0,"top_p":1.0,"truncation":"disabled","usage":{"input_tokens":26,"input_tokens_details":{"cached_tokens":0},"output_tokens":7,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":33},"user":null,"metadata":{}}}
    TEXT

    partials = []

    body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body: ->(b) do
        body = JSON.parse(b, symbolize_names: true)
        true
      end,
    ).to_return(status: 200, body: response_payload)

    model
      .to_llm
      .generate("Say: Hello World", user: Discourse.system_user, output_thinking: true) do |partial|
        partials << partial
      end

    expect(body[:include]).to eq(["reasoning.encrypted_content"])
    expect(body[:reasoning][:summary]).to eq("auto")

    expect(partials.length).to eq(4)

    expect(partials[0]).to eq(
      DiscourseAi::Completions::Thinking.new(message: "**Craft", partial: true),
    )

    expect(partials[1]).to eq(DiscourseAi::Completions::Thinking.new(message: "ing", partial: true))
    final_thinking =
      DiscourseAi::Completions::Thinking.new(
        message: "**Crafting",
        partial: false,
        provider_info: {
          open_ai_responses: {
            reasoning_id: "rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25",
            encrypted_content: "ABC",
            next_message_id: "msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba",
          },
        },
      )
    expect(partials[2]).to eq(final_thinking)
    expect(partials[2].provider_info[:open_ai_responses]).to include(
      reasoning_id: "rs_0391d4281ead19e40069142428f734819da32f5c13bd277a25",
      next_message_id: "msg_0e7bcfab8fc907240069152d1173f48192a1f37340a24e4fba",
    )
    expect(partials[3]).to eq("hello")

    log = AiApiAuditLog.last

    expect(log).to be_present
    expect(log.request_tokens).to eq(26)
    expect(log.response_tokens).to eq(7)
    expect(log.cache_read_tokens).to eq(0)
  end

  it "can perform simple streaming completion" do
    response_payload = <<~TEXT
      event: response.created
      data: {"type":"response.created","sequence_number":0,"response":{"id":"resp_6848d84bee44819d98e5f4f5103562090333bc932679b022","object":"response","created_at":1749604427,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":"auto","tools":[],"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.in_progress
      data: {"type":"response.in_progress","sequence_number":1,"response":{"id":"resp_6848d84bee44819d98e5f4f5103562090333bc932679b022","object":"response","created_at":1749604427,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":"auto","tools":[],"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.output_item.added
      data: {"type":"response.output_item.added","sequence_number":2,"output_index":0,"item":{"id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","type":"message","status":"in_progress","content":[],"role":"assistant"}}

      event: response.content_part.added
      data: {"type":"response.content_part.added","sequence_number":3,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"part":{"type":"output_text","annotations":[],"text":""}}

      event: response.output_text.delta
      data: {"type":"response.output_text.delta","sequence_number":4,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"delta":"Hello"}

      event: response.output_text.delta
      data: {"type":"response.output_text.delta","sequence_number":5,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"delta":" "}

      event: response.output_text.delta
      data: {"type":"response.output_text.delta","sequence_number":5,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"delta":"World"}

      event: response.output_text.done
      data: {"type":"response.output_text.done","sequence_number":5,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"text":"Hello World"}

      event: response.content_part.done
      data: {"type":"response.content_part.done","sequence_number":6,"item_id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","output_index":0,"content_index":0,"part":{"type":"output_text","annotations":[],"text":"Hello World"}}

      event: response.output_item.done
      data: {"type":"response.output_item.done","sequence_number":7,"output_index":0,"item":{"id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","type":"message","status":"completed","content":[{"type":"output_text","annotations":[],"text":"Hello World"}],"role":"assistant"}}

      event: response.completed
      data: {"type":"response.completed","sequence_number":8,"response":{"id":"resp_6848d84bee44819d98e5f4f5103562090333bc932679b022","object":"response","created_at":1749604427,"status":"completed","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[{"id":"msg_6848d84c3bc8819dace0eadec6e205090333bc932679b022","type":"message","status":"completed","content":[{"type":"output_text","annotations":[],"text":"Hello"}],"role":"assistant"}],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"default","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":"auto","tools":[],"top_p":1.0,"truncation":"disabled","usage":{"input_tokens":35,"input_tokens_details":{"cached_tokens":5},"output_tokens":9,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":37},"user":null,"metadata":{}}}
    TEXT

    partials = []

    stub_request(:post, "https://api.openai.com/v1/responses").to_return(
      status: 200,
      body: response_payload,
    )

    model
      .to_llm
      .generate("Say: Hello World", user: Discourse.system_user) { |partial| partials << partial }

    expect(partials).to eq(["Hello", " ", "World"])

    log = AiApiAuditLog.last

    # note: our report counts cache and request tokens separately see: DiscourseAi::Completions::Report
    expect(log).to be_present
    expect(log.request_tokens).to eq(30)
    expect(log.response_tokens).to eq(9)
    expect(log.cache_read_tokens).to eq(5)
  end

  it "can properly stream tool calls" do
    response_payload = <<~TEXT
      event: response.created
      data: {"type":"response.created","sequence_number":0,"response":{"id":"resp_684910c81eec81a3a9222aa336d9fcf202d35c1819a50f63","object":"response","created_at":1749618888,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":{"type":"function","name":"echo"},"tools":[{"type":"function","description":"Used for testing of llms, will echo the param given to it","name":"echo","parameters":{"type":"object","properties":{"string":{"type":"string","description":"string to echo"}},"required":["string"]},"strict":true}],"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.in_progress
      data: {"type":"response.in_progress","sequence_number":1,"response":{"id":"resp_684910c81eec81a3a9222aa336d9fcf202d35c1819a50f63","object":"response","created_at":1749618888,"status":"in_progress","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"auto","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":{"type":"function","name":"echo"},"tools":[{"type":"function","description":"Used for testing of llms, will echo the param given to it","name":"echo","parameters":{"type":"object","properties":{"string":{"type":"string","description":"string to echo"}},"required":["string"]},"strict":true}],"top_p":1.0,"truncation":"disabled","usage":null,"user":null,"metadata":{}}}

      event: response.output_item.added
      data: {"type":"response.output_item.added","sequence_number":2,"output_index":0,"item":{"id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","type":"function_call","status":"in_progress","arguments":"","call_id":"call_TQyfNmFnKblzXl5rlcGeIsg5","name":"echo"}}

      event: response.function_call_arguments.delta
      data: {"type":"response.function_call_arguments.delta","sequence_number":3,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"delta":"{\\""}

      event: response.function_call_arguments.delta
      data: {"type":"response.function_call_arguments.delta","sequence_number":4,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"delta":"string"}

      event: response.function_call_arguments.delta
      data: {"type":"response.function_call_arguments.delta","sequence_number":5,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"delta":"\\":\\""}

      event: response.function_call_arguments.delta
      data: {"type":"response.function_call_arguments.delta","sequence_number":6,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"delta":"hello"}

      event: response.function_call_arguments.delta
      data: {"type":"response.function_call_arguments.delta","sequence_number":7,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"delta":"\\"}"}

      event: response.function_call_arguments.done
      data: {"type":"response.function_call_arguments.done","sequence_number":8,"item_id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","output_index":0,"arguments":"{\\"string\\":\\"hello\\"}"}

      event: response.output_item.done
      data: {"type":"response.output_item.done","sequence_number":9,"output_index":0,"item":{"id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","type":"function_call","status":"completed","arguments":"{\\"string\\":\\"hello\\"}","call_id":"call_TQyfNmFnKblzXl5rlcGeIsg5","name":"echo"}}

      event: response.completed
      data: {"type":"response.completed","sequence_number":10,"response":{"id":"resp_684910c81eec81a3a9222aa336d9fcf202d35c1819a50f63","object":"response","created_at":1749618888,"status":"completed","background":false,"error":null,"incomplete_details":null,"instructions":null,"max_output_tokens":null,"model":"gpt-4.1-nano-2025-04-14","output":[{"id":"fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63","type":"function_call","status":"completed","arguments":"{\\"string\\":\\"hello\\"}","call_id":"call_TQyfNmFnKblzXl5rlcGeIsg5","name":"echo"}],"parallel_tool_calls":true,"previous_response_id":null,"reasoning":{"effort":null,"summary":null},"service_tier":"default","store":true,"temperature":1.0,"text":{"format":{"type":"text"}},"tool_choice":{"type":"function","name":"echo"},"tools":[{"type":"function","description":"Used for testing of llms, will echo the param given to it","name":"echo","parameters":{"type":"object","properties":{"string":{"type":"string","description":"string to echo"}},"required":["string"]},"strict":true}],"top_p":1.0,"truncation":"disabled","usage":{"input_tokens":71,"input_tokens_details":{"cached_tokens":0},"output_tokens":6,"output_tokens_details":{"reasoning_tokens":0},"total_tokens":77},"user":null,"metadata":{}}}

    TEXT

    partials = []

    stub_request(:post, "https://api.openai.com/v1/responses").to_return(
      status: 200,
      body: response_payload,
    )

    model
      .to_llm
      .generate(
        prompt_with_tools,
        user: Discourse.system_user,
        partial_tool_calls: true,
      ) { |partial| partials << partial.dup }

    # the partial tools are deduped
    expect(partials.length).to eq(1)

    expect(partials.first).to be_a(DiscourseAi::Completions::ToolCall)
    expect(partials.first.name).to eq("echo")
    expect(partials.first.parameters).to eq({ string: "hello" })
    expect(partials.first.id).to eq("call_TQyfNmFnKblzXl5rlcGeIsg5")
    expect(partials.first.provider_data).to include(
      open_ai_responses: {
        id: "fc_684910c8b68881a3b43610e1d57ef00702d35c1819a50f63",
        call_id: "call_TQyfNmFnKblzXl5rlcGeIsg5",
      },
    )
  end

  it "can handle non streaming tool calls" do
    response_object = {
      id: "resp_68491ed72974819f94652a73fb58109c08901d75ebf6c66e",
      object: "response",
      created_at: 1_749_622_487,
      status: "completed",
      background: false,
      error: nil,
      incomplete_details: nil,
      instructions: nil,
      max_output_tokens: nil,
      model: "gpt-4.1-nano-2025-04-14",
      output: [
        {
          id: "fc_68491ed75e0c819f87462ff642c58d2e08901d75ebf6c66e",
          type: "function_call",
          status: "completed",
          arguments: "{\"string\":\"sam\"}",
          call_id: "call_UdxBpinIVc5nRZ0VnWJIgneA",
          name: "echo",
        },
      ],
      parallel_tool_calls: true,
      previous_response_id: nil,
      reasoning: {
        effort: nil,
        summary: nil,
      },
      service_tier: "default",
      store: true,
      temperature: 1.0,
      text: {
        format: {
          type: "text",
        },
      },
      tool_choice: {
        type: "function",
        name: "echo",
      },
      tools: [
        {
          type: "function",
          description: "Used for testing of llms, will echo the param given to it",
          name: "echo",
          parameters: {
            type: "object",
            properties: {
              string: {
                type: "string",
                description: "string to echo",
              },
            },
            required: ["string"],
          },
          strict: true,
        },
      ],
      top_p: 1.0,
      truncation: "disabled",
      usage: {
        input_tokens: 73,
        input_tokens_details: {
          cached_tokens: 0,
        },
        output_tokens: 6,
        output_tokens_details: {
          reasoning_tokens: 0,
        },
        total_tokens: 79,
      },
      user: nil,
      metadata: {
      },
    }

    stub_request(:post, "https://api.openai.com/v1/responses").to_return(
      status: 200,
      body: response_object.to_json,
    )

    result = model.to_llm.generate(prompt_with_tools, user: Discourse.system_user)

    expect(result).to be_a(DiscourseAi::Completions::ToolCall)
    expect(result.name).to eq("echo")
    expect(result.parameters).to eq({ string: "sam" })
    expect(result.id).to eq("call_UdxBpinIVc5nRZ0VnWJIgneA")
    expect(result.provider_data).to include(
      open_ai_responses: {
        id: "fc_68491ed75e0c819f87462ff642c58d2e08901d75ebf6c66e",
        call_id: "call_UdxBpinIVc5nRZ0VnWJIgneA",
      },
    )
  end

  it "records cache-write tokens and configured cost for non-streaming responses" do
    model.update!(
      name: "gpt-5.6-luna",
      input_cost: 1.0,
      cached_input_cost: 0.1,
      cache_write_cost: 1.25,
      output_cost: 6.0,
    )
    stub_request(:post, "https://api.openai.com/v1/responses").to_return(
      status: 200,
      body: {
        output: [{ type: "message", content: [{ type: "output_text", text: "ok" }] }],
        usage: {
          input_tokens: 2_006,
          output_tokens: 300,
          input_tokens_details: {
            cached_tokens: 1_920,
            cache_write_tokens: 64,
          },
        },
      }.to_json,
    )

    result = model.to_llm.generate("hello", user: Discourse.system_user)

    expect(result).to eq("ok")
    log = AiApiAuditLog.last
    expect(log.request_tokens).to eq(22)
    expect(log.response_tokens).to eq(300)
    expect(log.cache_read_tokens).to eq(1_920)
    expect(log.cache_write_tokens).to eq(64)
    expect(log.estimated_cost).to eq(BigDecimal("0.002094"))
  end

  it "accepts xhigh as reasoning_effort for responses API" do
    model.update!(provider_params: { reasoning_effort: "xhigh" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )

    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:reasoning]).to include(effort: "xhigh", summary: "auto")
  end

  it "sends native max effort and pro mode for GPT-5.6" do
    model.update!(
      name: "gpt-5.6-sol",
      provider_params: {
        reasoning_effort: "max",
        reasoning_mode: "pro",
      },
    )

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )
    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user, { temperature: 0.7, top_p: 0.9 })

    expect(parsed_body[:reasoning]).to eq(summary: "auto", effort: "max", mode: "pro")
    expect(parsed_body).not_to have_key(:temperature)
    expect(parsed_body).not_to have_key(:top_p)
  end

  it "uses the provider's default effort for pro mode" do
    model.update!(name: "gpt-5.6-sol", provider_params: { reasoning_mode: "pro" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )
    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    expect(endpoint.prepare_model_params({})[:reserved_output_tokens]).to eq(25_000)
    endpoint.perform_completion!(dialect, Discourse.system_user, { temperature: 0.7, top_p: 0.9 })

    expect(parsed_body[:reasoning]).to eq(summary: "auto", mode: "pro")
    expect(parsed_body).not_to have_key(:temperature)
    expect(parsed_body).not_to have_key(:top_p)
  end

  it "sends standard reasoning mode for custom model names" do
    model.update!(
      name: "future-reasoning-deployment",
      provider_params: {
        reasoning_mode: "standard",
      },
    )

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )
    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:reasoning]).to eq(summary: "auto", mode: "standard")
  end

  it "omits unsupported reasoning modes" do
    model.update!(provider_params: { reasoning_mode: "unsupported" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )
    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:reasoning]).to eq(summary: "auto")
  end

  it "accepts none as reasoning_effort for responses API" do
    model.update!(provider_params: { reasoning_effort: "none" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )

    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:reasoning]).to include(effort: "none", summary: "auto")
  end

  describe "GPT-6 reasoning" do
    let(:prompt) { DiscourseAi::Completions::Prompt.new("Summarize the topic") }
    let(:dialect) { DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model) }

    def request_body(**params)
      body = nil
      stub_request(:post, model.url)
        .with { |request| body = JSON.parse(request.body, symbolize_names: true) }
        .to_return(body: { output: [] }.to_json)
      described_class.new(model).perform_completion!(dialect, Discourse.system_user, params)
      body
    end

    it "uses low instead of disabling reasoning for Sol and Astra, including dated snapshots" do
      %w[gpt-6.1-sol gpt-6.2-sol gpt-6.3-astra gpt-6.3-astra-2026-12-11].each do |name|
        model.update!(name:, provider_params: { reasoning_effort: "none" })

        body = request_body(temperature: 0.7, top_p: 0.9)

        expect(body).to include(model: name, reasoning: { effort: "low", summary: "auto" })
        expect(body).not_to have_key(:temperature)
        expect(body).not_to have_key(:top_p)
      end
    end

    it "keeps reasoning disabled when explicitly requested for Luna" do
      model.update!(name: "gpt-6-luna")

      expect(request_body(thinking_effort: "none").dig(:reasoning, :effort)).to eq("none")
    end

    it "omits sampling controls when using Luna's default reasoning" do
      model.update!(name: "gpt-6-luna")

      body = request_body(temperature: 0.7, top_p: 0.9)

      expect(body[:reasoning]).to eq(summary: "auto")
      expect(body).not_to have_key(:temperature)
      expect(body).not_to have_key(:top_p)
    end

    it "omits unsupported pro mode on GPT-6.3 Astra" do
      model.update!(name: "gpt-6.3-astra", provider_params: { reasoning_mode: "pro" })

      expect(request_body[:reasoning]).to eq(summary: "auto")
    end
  end

  it "strips temperature and top_p when reasoning_effort is set" do
    model.update!(provider_params: { reasoning_effort: "high" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )

    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user, { temperature: 0.7, top_p: 0.9 })

    expect(parsed_body).not_to have_key(:temperature)
    expect(parsed_body).not_to have_key(:top_p)
  end

  it "uses reasoning object format for responses API" do
    model.update!(provider_params: { reasoning_effort: "medium" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )

    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:reasoning]).to include(effort: "medium", summary: "auto")
    expect(parsed_body).not_to have_key(:reasoning_effort)
    expect(parsed_body).to have_key(:input)
  end

  it "requests web search sources when native web search is enabled" do
    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )
    prompt.native_tools = ["web_search"]
    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:tools]).to include({ type: "web_search" })
    expect(parsed_body[:include]).to contain_exactly(
      "reasoning.encrypted_content",
      "web_search_call.action.sources",
    )
  end

  it "includes service_tier in converted responses payload" do
    model.update!(provider_params: { service_tier: "flex" })

    parsed_body = nil
    stub_request(:post, "https://api.openai.com/v1/responses").with(
      body:
        proc do |req_body|
          parsed_body = JSON.parse(req_body, symbolize_names: true)
          true
        end,
    ).to_return(status: 200, body: { output: [] }.to_json)

    prompt =
      DiscourseAi::Completions::Prompt.new(
        "You are a bot",
        messages: [type: :user, content: "hello"],
      )

    dialect = DiscourseAi::Completions::Dialects::OpenAiResponses.new(prompt, model)

    endpoint.perform_completion!(dialect, Discourse.system_user)

    expect(parsed_body[:service_tier]).to eq("flex")
    expect(parsed_body).to have_key(:input)
    expect(parsed_body).not_to have_key(:messages)
  end
end
