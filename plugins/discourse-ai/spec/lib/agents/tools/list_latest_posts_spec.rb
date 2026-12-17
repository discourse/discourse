# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListLatestPosts do
  fab!(:member, :user)
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:public_post) { Fabricate(:post, raw: "A public post about 猫") }
  fab!(:private_post) { Fabricate(:post, topic: Fabricate(:topic, category: private_category)) }

  before do
    enable_current_plugin
    group.add(member)
  end

  def tool_for(read_private:)
    described_class.new(
      {},
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "lists posts the requester can see only when private reads are on, without full text" do
    expect(described_class.name).to eq("discourse_list_latest_posts")

    public_only = tool_for(read_private: false).invoke[:posts]
    expect(public_only.pluck(:id)).to eq([public_post.id])
    expect(public_only.first).to include(excerpt: be_present)
    expect(public_only.first).not_to have_key(:raw)

    expect(tool_for(read_private: true).invoke[:posts].pluck(:id)).to eq(
      [private_post.id, public_post.id],
    )
  end
end
