# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::GetTopicViewStats do
  fab!(:member, :user)
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:topic) { Fabricate(:topic, category: private_category) }

  before do
    enable_current_plugin
    group.add(member)
  end

  def tool_for(topic, read_private:)
    described_class.new(
      { topic_id: topic.id },
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "reads view counts of topics the requester can see only when private reads are on" do
    stat = Fabricate(:topic_view_stat, topic:, viewed_at: 1.day.ago)
    pm = Fabricate(:private_message_topic, user: member, recipient: Fabricate(:user))
    pm_stat = Fabricate(:topic_view_stat, topic: pm, viewed_at: 1.day.ago)

    expect(described_class.name).to eq("discourse_get_topic_view_stats")
    expect(tool_for(topic, read_private: false).invoke).to eq(
      status: "error",
      error: I18n.t("mcp.errors.topic_not_found"),
    )
    expect(tool_for(topic, read_private: true).invoke[:view_stats]).to contain_exactly(
      include(views: stat.anonymous_views + stat.logged_in_views),
    )
    expect(tool_for(pm, read_private: true).invoke[:view_stats]).to contain_exactly(
      include(views: pm_stat.anonymous_views + pm_stat.logged_in_views),
    )
  end
end
