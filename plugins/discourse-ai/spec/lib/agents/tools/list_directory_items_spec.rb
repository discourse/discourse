# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListDirectoryItems do
  fab!(:member, :user)
  fab!(:target, :user)
  fab!(:group) do
    Fabricate(
      :group,
      members_visibility_level: Group.visibility_levels[:members],
      users: [member, target],
    )
  end

  before do
    enable_current_plugin
    DirectoryItem.create!(
      period_type: DirectoryItem.period_types[:all],
      user: target,
      likes_received: 1,
      likes_given: 1,
      topics_entered: 1,
      days_visited: 1,
      posts_read: 1,
      topic_count: 1,
      post_count: 1,
    )
  end

  def tool_for(read_private:, parameters: { period: "all", group: group.name })
    described_class.new(
      parameters,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "lists the directory as the reader the private option allows" do
    expect(described_class.name).to eq("discourse_list_directory_items")
    expect(
      tool_for(read_private: false, parameters: { period: "all" }).invoke[:directory_items].pluck(
        :id,
      ),
    ).to eq([target.id])
    expect(tool_for(read_private: false).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.group_not_found"),
    )
    expect(tool_for(read_private: true).invoke[:directory_items].pluck(:id)).to eq([target.id])
  end
end
