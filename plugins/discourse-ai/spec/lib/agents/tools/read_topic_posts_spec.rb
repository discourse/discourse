# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ReadTopicPosts do
  fab!(:admin)
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic:, raw: "first post body") }
  fab!(:second_post) { Fabricate(:post, topic:, raw: "second post body") }

  before { enable_current_plugin }

  it "matches MCP selection modes, keeps whispers in private conversations, and excludes PMs" do
    expect(described_class.name).to eq("discourse_read_topic_posts")

    SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
    whisper = Fabricate(:post, topic:, user: admin, post_type: Post.types[:whisper])
    deleted_post = Fabricate(:post, topic:, user: admin, raw: "deleted post body")
    deleted_post.trash!(admin)
    pm = Fabricate(:private_message_topic, user: admin)
    Fabricate(:post, topic: pm, user: admin)

    params = { topic_id: topic.id, selection_mode: "earliest", limit: 2 }
    agent_result =
      described_class.new(
        params,
        bot_user: Discourse.system_user,
        llm: nil,
        context: DiscourseAi::Agents::BotContext.new(user: admin),
      ).invoke
    mcp_result =
      DiscourseMcp::Tools::ReadTopicPosts.call(
        arguments: params.stringify_keys,
        request_context:
          instance_double(
            DiscourseMcp::RequestContext,
            user: admin,
            guardian: admin.guardian,
            has_scopes?: true,
          ),
      ).fetch(:structuredContent)

    expect(agent_result[:posts].pluck(:id)).to eq(mcp_result[:posts].pluck(:id))
    expect(agent_result[:posts].pluck(:id)).to eq([first_post.id, second_post.id])

    shared_ctx = DiscourseAi::Agents::BotContext.new(user: admin, topic:)
    private_ctx = private_conversation_context(admin)
    latest_params = { topic_id: topic.id, selection_mode: "latest", limit: 5 }

    shared_ids =
      described_class.new(
        latest_params,
        bot_user: Discourse.system_user,
        llm: nil,
        agent_options: {
          "read_private" => true,
        },
        context: shared_ctx,
      ).invoke[
        :posts
      ].pluck(:id)
    expect(shared_ids).to eq([first_post.id, second_post.id])

    private_ids =
      described_class.new(
        latest_params,
        bot_user: Discourse.system_user,
        llm: nil,
        agent_options: {
          "read_private" => true,
        },
        context: private_ctx,
      ).invoke[
        :posts
      ].pluck(:id)
    expect(private_ids).to eq([first_post.id, second_post.id, whisper.id])

    # around_post after a filtered whisper still returns the visible target with limit: 1
    post_after_whisper = Fabricate(:post, topic:, raw: "visible post after whisper")
    around_ids =
      described_class.new(
        {
          topic_id: topic.id,
          selection_mode: "around_post",
          post_number: post_after_whisper.post_number,
          limit: 1,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        agent_options: {
          "read_private" => true,
        },
        context: shared_ctx,
      ).invoke[
        :posts
      ].pluck(:id)
    expect(around_ids).to eq([post_after_whisper.id])

    # around_post at the end of the topic backfills earlier visible posts up to limit
    backfill_ids =
      described_class.new(
        {
          topic_id: topic.id,
          selection_mode: "around_post",
          post_number: post_after_whisper.post_number,
          limit: 3,
        },
        bot_user: Discourse.system_user,
        llm: nil,
        agent_options: {
          "read_private" => true,
        },
        context: shared_ctx,
      ).invoke[
        :posts
      ].pluck(:id)
    expect(backfill_ids).to eq([first_post.id, second_post.id, post_after_whisper.id])

    pm_result =
      described_class.new(
        { topic_id: pm.id, selection_mode: "earliest", limit: 5 },
        bot_user: Discourse.system_user,
        llm: nil,
        agent_options: {
          "read_private" => true,
        },
        context: private_ctx,
      ).invoke
    expect(pm_result[:status]).to eq("error")
  end
end
