# frozen_string_literal: true

RSpec.describe "AI admin edit endpoints" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:llm_model)
  fab!(:embedding_definition)
  fab!(:ai_mcp_server)

  before { enable_current_plugin }

  # parity: plugin-ai.llms.edit.json
  it "loads an LLM for its edit page" do
    sign_in(admin)

    get "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}/edit.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body["ai_llm"]["id"]).to eq(llm_model.id)
  end

  # parity: plugin-ai.embeddings.edit.json
  it "loads an embedding definition for its edit page" do
    sign_in(admin)

    get "/admin/plugins/discourse-ai/ai-embeddings/#{embedding_definition.id}/edit.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body.to_s).to include(embedding_definition.display_name)
  end

  # parity: plugin-ai.mcp-servers.edit.json
  it "loads an MCP server for its edit page, also under ai-tools" do
    DiscourseAi::Mcp::ToolRegistry.stubs(:tool_definitions_for).returns([])
    sign_in(admin)

    get "/admin/plugins/discourse-ai/ai-mcp-servers/#{ai_mcp_server.id}/edit.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body.to_s).to include(ai_mcp_server.name)

    get "/admin/plugins/discourse-ai/ai-tools/mcp-servers/#{ai_mcp_server.id}/edit.json"
    expect(response.status).to eq(200)
  end

  # parity: plugin-ai.edit.missing
  it "returns 404 for an unknown record" do
    sign_in(admin)

    get "/admin/plugins/discourse-ai/ai-llms/0/edit.json"
    expect(response.status).to eq(404)
    get "/admin/plugins/discourse-ai/ai-embeddings/0/edit.json"
    expect(response.status).to eq(404)
  end

  # parity: plugin-ai.edit.access
  it "returns 404 for a moderator" do
    sign_in(moderator)

    get "/admin/plugins/discourse-ai/ai-llms/#{llm_model.id}/edit.json"
    expect(response.status).to eq(404)
  end
end
