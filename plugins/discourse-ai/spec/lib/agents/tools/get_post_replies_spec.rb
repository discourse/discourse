# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetPostReplies do
  fab!(:member, :user)
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:topic) { Fabricate(:topic, category: private_category) }
  fab!(:original) { Fabricate(:post, topic:) }
  fab!(:reply) do
    Fabricate(:post, topic:, reply_to_post_number: original.post_number, raw: "A reply about 猫")
  end

  before do
    enable_current_plugin
    group.add(member)
    PostReply.create!(post: original, reply:)
  end

  def tool_for(read_private:)
    described_class.new(
      { post_id: original.id, mode: "direct_replies" },
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "returns replies the requester can see only when private reads are on, without full text" do
    expect(described_class.name).to eq("discourse_get_post_replies")
    expect(tool_for(read_private: false).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.post_not_found"),
    )

    posts = tool_for(read_private: true).invoke[:posts]
    expect(posts.pluck(:id)).to eq([reply.id])
    expect(posts.first).to include(excerpt: be_present)
    expect(posts.first).not_to have_key(:raw)
  end
end
