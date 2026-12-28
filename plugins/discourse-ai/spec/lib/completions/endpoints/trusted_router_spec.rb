# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::Endpoints::TrustedRouter do
  fab!(:user)
  fab!(:trusted_router_model)

  before { enable_current_plugin }

  it "is the endpoint for the trusted_router provider" do
    expect(DiscourseAi::Completions::Endpoints::Base.endpoint_for(trusted_router_model)).to eq(
      described_class,
    )
  end

  it "sends the app headers and leaves out OpenRouter's provider routing" do
    trusted_router_model.update!(
      provider_params: {
        provider_quantizations: "int8,int16",
        provider_order: "Google, Amazon Bedrock",
      },
    )

    parsed_body = nil
    stub_request(:post, "https://api.trustedrouter.com/v1/chat/completions").with(
      body: proc { |body| parsed_body = JSON.parse(body, symbolize_names: true) },
      headers: {
        "Content-Type" => "application/json",
        "X-Title" => "Discourse AI",
        "HTTP-Referer" => "https://www.discourse.org/ai",
        "Authorization" => "Bearer 123",
      },
    ).to_return(
      status: 200,
      body: { "choices" => [message: { role: "assistant", content: "world" }] }.to_json,
    )

    proxy = DiscourseAi::Completions::Llm.proxy(trusted_router_model)
    result = proxy.generate("hello", user: user)

    expect(result).to eq("world")
    expect(parsed_body).to eq(
      model: "z-ai/glm-5.3-flash",
      messages: [
        { role: "system", content: "You are a helpful bot" },
        { role: "user", content: "hello" },
      ],
    )
  end

  it "sends thinking effort using the reasoning parameter" do
    parsed_body = nil
    stub_request(:post, trusted_router_model.url).with(
      body: proc { |body| parsed_body = JSON.parse(body, symbolize_names: true) },
    ).to_return(
      status: 200,
      body: { "choices" => [message: { role: "assistant", content: "reasoned" }] }.to_json,
    )

    proxy = DiscourseAi::Completions::Llm.proxy(trusted_router_model)
    proxy.generate("hello", user: user, thinking_effort: "high")

    expect(parsed_body[:reasoning]).to eq(effort: "high")
    expect(parsed_body).not_to have_key(:reasoning_effort)
  end

  it "requests usage when streaming and logs it under TrustedRouter" do
    parsed_body = nil
    stub_request(:post, trusted_router_model.url).with(
      body: proc { |body| parsed_body = JSON.parse(body, symbolize_names: true) },
    ).to_return(status: 200, body: <<~SSE)
      data: {"choices":[{"delta":{"content":"world"},"finish_reason":"stop"}]}

      data: {"choices":[],"usage":{"prompt_tokens":10,"completion_tokens":5}}

      data: [DONE]

    SSE

    streamed = +""
    proxy = DiscourseAi::Completions::Llm.proxy(trusted_router_model)
    proxy.generate("hello", user: user) { |partial| streamed << partial }

    expect(streamed).to eq("world")
    expect(parsed_body).to include(stream: true, stream_options: { include_usage: true })
    expect(AiApiAuditLog.last).to have_attributes(
      provider_id: AiApiAuditLog::Provider::TrustedRouter,
      request_tokens: 10,
      response_tokens: 5,
    )
  end
end
