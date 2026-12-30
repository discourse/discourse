# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::FilterTopics do
  fab!(:user)
  fab!(:group)
  fab!(:public_category, :category)
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:public_topic) { Fabricate(:topic, category: public_category) }
  fab!(:private_topic) { Fabricate(:topic, category: private_category) }

  before do
    enable_current_plugin
    group.add(user)
  end

  def invoke_tool(params, agent_options: {})
    described_class.new(
      params,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options:,
      context: DiscourseAi::Agents::BotContext.new(user:),
    ).invoke
  end

  it "matches MCP filtered topics with read_private and hides private categories by default" do
    expect(described_class.name).to eq("discourse_filter_topics")
    expect(described_class.signature.dig(:json_schema, "properties", "view", "enum")).to eq(
      %w[filtered top],
    )

    params = { view: "filtered", filter: "order:latest" }
    default_ids = invoke_tool(params)[:results].pluck(:id)
    expect(default_ids).to include(public_topic.id)
    expect(default_ids).not_to include(private_topic.id)

    agent_result = invoke_tool(params, agent_options: { "read_private" => true })
    mcp_result =
      DiscourseMcp::Tools::FilterTopics.call(
        arguments: params.stringify_keys,
        request_context:
          instance_double(DiscourseMcp::RequestContext, user:, guardian: user.guardian),
      ).fetch(:structuredContent)

    expect(agent_result[:results].pluck(:id)).to eq(mcp_result[:results].pluck(:id))
    expect(agent_result[:results].pluck(:id)).to include(public_topic.id, private_topic.id)
    expect(agent_result[:meta][:has_more]).to eq(mcp_result[:meta][:has_more])
  end

  it "rejects the hot view for agents" do
    result = invoke_tool({ view: "hot" })
    expect(result[:status]).to eq("error")
  end
end
