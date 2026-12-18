# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListTopics do
  fab!(:member, :user)
  fab!(:group)
  fab!(:private_category) { Fabricate(:private_category, group:) }
  fab!(:public_topic) { Fabricate(:topic, title: "A public topic about 猫 cats") }
  fab!(:private_topic) { Fabricate(:topic, category: private_category) }

  before do
    enable_current_plugin
    group.add(member)
  end

  def tool_for(read_private:, limit: nil)
    described_class.new(
      { limit: }.compact,
      bot_user: Discourse.system_user,
      llm: nil,
      agent_options: {
        "read_private" => read_private,
      },
      context: DiscourseAi::Agents::BotContext.new(user: member),
    )
  end

  it "lists topics the requester can see only when private reads are on" do
    expect(described_class.name).to eq("discourse_topic_list")
    expect(tool_for(read_private: false).invoke[:topics].pluck(:id)).to eq([public_topic.id])
    expect(tool_for(read_private: true).invoke[:topics].pluck(:id)).to contain_exactly(
      public_topic.id,
      private_topic.id,
    )
    expect(tool_for(read_private: true, limit: 1).invoke[:topics].size).to eq(1)
    expect(tool_for(read_private: true, limit: 0).invoke[:status]).to eq("error")
  end
end
