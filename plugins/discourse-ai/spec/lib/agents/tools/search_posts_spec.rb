# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::SearchPosts do
  fab!(:user)
  fab!(:group)
  fab!(:public_post) { Fabricate(:post, raw: "uniquezebra public forum post") }
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:private_topic) { Fabricate(:topic, category: private_category) }
  fab!(:private_post) do
    Fabricate(:post, topic: private_topic, raw: "uniquezebra private category post")
  end
  fab!(:pm_topic) do
    Fabricate(
      :private_message_topic,
      user:,
      topic_allowed_users: [
        Fabricate.build(:topic_allowed_user, user:),
        Fabricate.build(:topic_allowed_user, user: Fabricate(:user)),
      ],
    )
  end
  fab!(:pm_post) { Fabricate(:post, topic: pm_topic, user:, raw: "uniquezebra private message") }

  before do
    enable_current_plugin
    group.add(user)
    SearchIndexer.enable
    [public_post.topic, public_post, private_topic, private_post, pm_topic, pm_post].each do |rec|
      SearchIndexer.index(rec, force: true)
    end
  end

  def invoke_tool(query:, context:, agent_options: {})
    described_class.new(
      { query: },
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options:,
      context:,
    ).invoke
  end

  it "matches MCP for forum posts with read_private, hides private categories by default, and excludes PMs" do
    expect(described_class.name).to eq("discourse_search_posts")

    private_ctx = private_conversation_context(user)
    expect(invoke_tool(query: "uniquezebra", context: private_ctx)[:posts].pluck(:id)).to eq(
      [public_post.id],
    )
    expect(invoke_tool(query: "uniquezebra in:messages", context: private_ctx)[:status]).to eq(
      "error",
    )

    agent_result =
      invoke_tool(
        query: "uniquezebra",
        context: private_ctx,
        agent_options: {
          "read_private" => true,
        },
      )
    mcp_result =
      DiscourseMcp::Tools::SearchPosts.call(
        arguments: {
          "query" => "uniquezebra",
        },
        request_context:
          instance_double(
            DiscourseMcp::RequestContext,
            user:,
            guardian: user.guardian,
            has_scopes?: false,
          ),
      ).fetch(:structuredContent)

    expect(agent_result[:posts].pluck(:id)).to eq(mcp_result[:posts].pluck(:id))
    expect(agent_result[:posts].pluck(:id)).to contain_exactly(public_post.id, private_post.id)
    expect(agent_result[:meta][:has_more]).to eq(mcp_result[:meta][:has_more])

    expect(
      invoke_tool(
        query: "uniquezebra in:messages",
        context: private_ctx,
        agent_options: {
          "read_private" => true,
        },
      )[
        :posts
      ],
    ).to be_empty
  end
end
