# frozen_string_literal: true

RSpec.describe CategoriesController do
  fab!(:admin)

  describe "#create" do
    before do
      SiteSetting.documentation_enabled = true
      SiteSetting.documentation_index_editor = true
      sign_in(admin)
    end

    it "defaults to staff creating topics and everyone replying" do
      post "/categories.json", params: { name: "Guides", category_type: "documentation" }, as: :json

      expect(response).to be_successful
      category = Category.find(response.parsed_body.dig("category", "id"))
      topic = Fabricate(:topic_with_op, category:, user: admin)
      member = Fabricate(:user).guardian
      expect(member.can_create_topic_on_category?(category)).to be(false)
      expect(member.can_create_post_on_topic?(topic)).to be(true)
      expect(Fabricate(:moderator).guardian.can_create_topic_on_category?(category)).to be(true)
    end

    it "preserves explicit permissions when creating a documentation category" do
      post "/categories.json",
           params: {
             name: "Internal guides",
             category_type: "documentation",
             permissions: {
               Group[:staff].name => CategoryGroup.permission_types[:full],
             },
           },
           as: :json

      expect(response).to be_successful
      expect(Category.find(response.parsed_body.dig("category", "id"))).to be_read_restricted
    end
  end
end
