# frozen_string_literal: true

RSpec.describe DiscourseAi::Agents::Tools::ListCategories do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  include_context "with AI bot enabled"

  describe "#process" do
    it "lists a restricted subcategory in a shared channel only with private reads enabled" do
      user = Fabricate(:admin)
      channel = Fabricate(:chat_channel)
      category =
        Fabricate(
          :private_category,
          group: Fabricate(:group),
          parent_category: Fabricate(:category),
        )
      context = DiscourseAi::Agents::BotContext.new(user:, channel_id: channel.id)
      options = { "read_private" => true }
      tool = described_class.new({}, bot_user:, llm:, context:, agent_options: options)
      expect(tool.invoke[:rows].map(&:first)).to include(category.name)
      expect(
        described_class.new({}, bot_user:, llm:, context:).invoke[:rows].map(&:first),
      ).not_to include(category.name)
    end

    it "lists unrestricted categories for a signed-in requester when login is required" do
      SiteSetting.login_required = true
      category = Fabricate(:category)
      context = DiscourseAi::Agents::BotContext.new(user: Fabricate(:user))
      expect(
        described_class.new({}, bot_user:, llm:, context:).invoke[:rows].map(&:first),
      ).to include(category.name)
    end

    it "list available categories" do
      Fabricate(:category, name: "america", posts_year: 999)

      info = described_class.new({}, bot_user: bot_user, llm: llm).invoke.to_s

      expect(info).to include("america")
      expect(info).to include("999")
    end
  end
end
