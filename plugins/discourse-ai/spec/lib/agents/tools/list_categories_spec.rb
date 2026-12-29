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

    it "matches MCP category IDs and order, masks hidden parents, and keeps legacy resolution" do
      expect(described_class.name).to eq("discourse_category_list")
      expect(described_class::LEGACY_NAME).to eq("categories")

      user = Fabricate(:user)
      group = Fabricate(:group)
      hidden_parent = Fabricate(:private_category, group:)
      public_child = Fabricate(:category)
      public_child.update_column(:parent_category_id, hidden_parent.id)

      context = DiscourseAi::Agents::BotContext.new(user:)
      agent_result =
        described_class.new(
          {},
          bot_user:,
          llm:,
          context:,
          agent_options: {
            "read_private" => true,
          },
        ).invoke
      mcp_result =
        DiscourseMcp::Tools::ListCategories.call(
          arguments: {
          },
          request_context:
            instance_double(DiscourseMcp::RequestContext, user:, guardian: user.guardian),
        ).fetch(:structuredContent)

      expect(agent_result[:rows].map { it[-2] }).to eq(mcp_result[:categories].pluck(:id))
      child_row = agent_result[:rows].find { it[-2] == public_child.id }
      child_mcp = mcp_result[:categories].find { it[:id] == public_child.id }
      expect(child_row[-1]).to be_nil
      expect(child_mcp[:parent_category_id]).to be_nil

      expect(AiToolAction.new(tool_name: "categories").tool_class).to eq(described_class)
      expect(DiscourseAi::Agents::WorkflowTool.find("builtin:categories")).to be_present
      expect(DiscourseAi::Agents::WorkflowTool.find("builtin")).to be_nil
      expect(described_class.accepted_options.first.localized_name).to be_present
    end
  end
end
