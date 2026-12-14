#frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ListTags do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  include_context "with AI bot enabled"

  before { SiteSetting.tagging_enabled = true }

  describe "#process" do
    it "counts only topics in categories the requester can read" do
      user = Fabricate(:user)
      pm = Fabricate(:private_message_topic, user: user, recipient: bot_user)
      group = Fabricate(:group)
      group.add(user)
      category = Fabricate(:private_category, group: group)
      tag = Fabricate(:tag)
      Fabricate(:topic, category:, tags: [tag], visible: false)
      draft_tag = Fabricate(:tag)
      draft = Fabricate(:topic, category:, tags: [tag, draft_tag])
      SharedDraft.create!(topic: draft, category:)
      Fabricate(
        :topic,
        category: Fabricate(:private_category, group: Fabricate(:group)),
        tags: [tag],
      )

      context = DiscourseAi::Agents::BotContext.new(user:, topic: pm)
      options = { "read_private" => true }
      tool = described_class.new({}, bot_user:, llm:, context:, agent_options: options)
      expect(tool.invoke[:rows]).to contain_exactly([tag.name, 1])
    end

    it "updates admin counts when the only topic with a tag is trashed and recovered" do
      admin = Fabricate(:admin)
      tag = Fabricate(:tag)
      category = Fabricate(:private_category, group: Fabricate(:group))
      topic = Fabricate(:topic, category:, tags: [tag])
      context = DiscourseAi::Agents::BotContext.new(user: admin)
      options = { "read_private" => true }
      tool = described_class.new({}, bot_user:, llm:, context:, agent_options: options)

      expect(tool.invoke[:rows]).to include([tag.name, 1])
      topic.trash!(admin)
      expect(tool.invoke[:rows].map(&:first)).not_to include(tag.name)
      topic.recover!
      expect(tool.invoke[:rows]).to include([tag.name, 1])
    end

    it "can generate correct info" do
      Fabricate(:tag, name: "america", public_topic_count: 100)
      Fabricate(:tag, name: "not_here", public_topic_count: 0)

      info = described_class.new({}, bot_user: bot_user, llm: llm).invoke

      expect(info.to_s).to include("america")
      expect(info.to_s).not_to include("not_here")
    end

    it "does not leak hidden staff-only tag names" do
      Fabricate(:tag, name: "america", public_topic_count: 100)
      hidden_tag = Fabricate(:tag, name: "secret_staff_tag", public_topic_count: 50)
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name])

      info = described_class.new({}, bot_user: bot_user, llm: llm).invoke

      expect(info.to_s).to include("america")
      expect(info.to_s).not_to include("secret_staff_tag")
    end
  end
end
