# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::SearchPosts do
  fab!(:user)
  fab!(:public_post) { Fabricate(:post, raw: "uniquezebra public forum post") }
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
    SearchIndexer.enable
    SearchIndexer.index(public_post.topic, force: true)
    SearchIndexer.index(public_post, force: true)
    SearchIndexer.index(pm_topic, force: true)
    SearchIndexer.index(pm_post, force: true)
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

  it "excludes PM posts in shared conversations and matches MCP in private conversations" do
    expect(described_class.name).to eq("discourse_search_posts")

    shared =
      DiscourseAi::Agents::BotContext.new(user:, topic: Fabricate(:topic, user:), messages: [])
    expect(
      invoke_tool(query: "uniquezebra", context: shared, agent_options: { "read_private" => true })[
        :posts
      ].pluck(:id),
    ).to eq([public_post.id])
    expect(
      invoke_tool(
        query: "uniquezebra in:messages",
        context: shared,
        agent_options: {
          "read_private" => true,
        },
      )[
        :posts
      ],
    ).to be_empty

    snapshot =
      DiscourseAi::Completions::HistorySnapshot.post(
        pm_post,
        guardian: user.guardian,
        bot_usernames: [Discourse.system_user.username],
      )
    private_ctx = private_conversation_context(user)
    private_ctx.history_snapshot = snapshot
    expect(invoke_tool(query: "uniquezebra in:messages", context: private_ctx)[:status]).to eq(
      "error",
    )

    private_result =
      invoke_tool(
        query: "uniquezebra in:messages",
        context: private_ctx,
        agent_options: {
          "read_private" => true,
        },
      )
    expect(snapshot.evidence_scope["pm_topic_ids"]).to be_nil
    mcp_result =
      DiscourseMcp::Tools::SearchPosts.call(
        arguments: {
          "query" => "uniquezebra in:messages",
        },
        request_context:
          instance_double(
            DiscourseMcp::RequestContext,
            user:,
            guardian: user.guardian,
            has_scopes?: true,
          ),
      ).fetch(:structuredContent)

    expect(private_result[:posts].pluck(:id)).to eq(mcp_result[:posts].pluck(:id))
    expect(private_result[:posts].pluck(:id)).to eq([pm_post.id])
    expect(private_result[:meta][:has_more]).to eq(mcp_result[:meta][:has_more])
  end
end
