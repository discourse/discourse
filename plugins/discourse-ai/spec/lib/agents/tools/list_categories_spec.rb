# frozen_string_literal: true

describe DiscourseAi::Agents::Tools::ListCategories do
  fab!(:llm_model)
  fab!(:bot_user, :admin)
  let(:llm) { DiscourseAi::Completions::Llm.proxy(llm_model) }

  include_context "with AI bot enabled"

  describe "#invoke" do
    it "lists only public categories for an admin" do
      category = Fabricate(:category, posts_year: 999)
      private_category =
        Fabricate(:private_category, parent_category: category, group: Group[:staff])
      context = DiscourseAi::Agents::BotContext.new(user: bot_user, guardian: bot_user.guardian)

      result = described_class.new({}, bot_user: bot_user, llm: llm, context: context).invoke

      expect(result[:rows]).to include(a_collection_including(category.name, 999, category.id))
      expect(result[:rows].map(&:first)).not_to include(private_category.name)
    end
  end
end
