# frozen_string_literal: true

RSpec.describe CategoriesController do
  fab!(:category)
  fab!(:admin)

  before { sign_in(admin) }

  describe "#create" do
    it "can enable the support type alongside another type while creating a category" do
      post "/categories.json",
           params: {
             name: "Multi Type",
             category_type: "discussion",
             category_types: %w[discussion support],
           }

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["category_types"].keys).to include("support", "discussion")
      expect(cat_json["enable_accepted_answers"]).to eq(true)
      expect(cat_json["custom_fields"]).not_to have_key("enable_accepted_answers")

      category = Category.find(cat_json["id"])
      expect(category.category_types.keys).to include(:support, :discussion)
      expect(category.enable_accepted_answers?).to eq(true)
    end
  end

  describe "#show" do
    it "serializes category_type_settings, omits redundant top-level keys and legacy custom fields, while keeping webhook compat" do
      DiscourseSolved::CategorySetting.create!(
        category:,
        enable_accepted_answers: true,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: true,
        shared_issues_enabled: false,
        auto_close_hours: 36,
      )
      CategoryCustomField.create!(
        category:,
        name: DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
        value: "false",
      )
      CategoryCustomField.create!(
        category:,
        name: DiscourseSolved::AUTO_CLOSE_HOURS_CUSTOM_FIELD,
        value: "12",
      )
      CategoryCustomField.create!(category:, name: "unrelated_field", value: "keep")

      get "/c/#{category.id}/show.json"

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["enable_accepted_answers"]).to eq(true)
      expect(cat_json).not_to have_key("notify_on_staff_accept_solved")
      expect(cat_json).not_to have_key("empty_box_on_unsolved")
      expect(cat_json).not_to have_key("shared_issues_enabled")
      expect(cat_json).not_to have_key("solved_auto_close_hours")
      expect(cat_json["category_type_settings"]).to include(
        "solved_topics_auto_close_hours" => 36,
        "notify_on_staff_accept_solved" => true,
        "empty_box_on_unsolved" => true,
        "shared_issues_enabled" => false,
      )
      expect(cat_json["custom_fields"]).to eq("unrelated_field" => "keep")

      webhook_json =
        WebHookCategorySerializer.new(category, scope: Guardian.new, root: false).as_json
      expect(webhook_json[:enable_accepted_answers]).to eq(true)
      expect(webhook_json[:custom_fields]).to eq(
        "unrelated_field" => "keep",
        "enable_accepted_answers" => "true",
      )
    end

    it "strips stale legacy custom fields when solved_enabled is false and echoing show payload on PUT preserves CategorySetting" do
      DiscourseSolved::CategorySetting.create!(
        category:,
        enable_accepted_answers: false,
        auto_close_hours: 72,
      )
      CategoryCustomField.create!(
        category:,
        name: DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
        value: "true",
      )
      CategoryCustomField.create!(
        category:,
        name: DiscourseSolved::AUTO_CLOSE_HOURS_CUSTOM_FIELD,
        value: "12",
      )
      CategoryCustomField.create!(category:, name: "unrelated_field", value: "keep")

      SiteSetting.solved_enabled = false
      allow(Discourse).to receive(:deprecate)

      get "/c/#{category.id}/show.json"
      expect(response.status).to eq(200)
      show_custom_fields = response.parsed_body.dig("category", "custom_fields")
      expect(show_custom_fields).to eq("unrelated_field" => "keep")

      webhook_json =
        WebHookCategorySerializer.new(category, scope: Guardian.new, root: false).as_json
      expect(webhook_json[:custom_fields]).to eq("unrelated_field" => "keep")

      put "/categories/#{category.id}.json",
          params: {
            name: category.name,
            custom_fields: show_custom_fields,
          }

      expect(response.status).to eq(200)
      expect(Discourse).not_to have_received(:deprecate)
      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: false,
        auto_close_hours: 72,
      )
    end
  end

  describe "#update" do
    it "can add the support type to the category" do
      expect(category.enable_accepted_answers?).to eq(false)

      put "/categories/#{category.id}.json", params: { category_types: ["support"] }

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["category_types"].keys).to include("support", "discussion")
      expect(cat_json["enable_accepted_answers"]).to eq(true)
      expect(cat_json["custom_fields"]).not_to have_key("enable_accepted_answers")

      expect(category.reload.category_types.keys).to include(:support)
      expect(category.reload.category_types.keys).to include(:discussion)
      expect(category.enable_accepted_answers?).to eq(true)
    end

    it "can update support category_type_settings" do
      Categories::Configure.call(
        guardian: admin.guardian,
        params: {
          category_type: "support",
          category_id: category.id,
        },
      )

      put "/categories/#{category.id}.json",
          params: {
            category_types: %w[discussion support],
            category_type_settings: {
              solved_topics_auto_close_hours: 72,
              notify_on_staff_accept_solved: false,
              empty_box_on_unsolved: false,
              shared_issues_enabled: false,
            },
          }

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["enable_accepted_answers"]).to eq(true)
      expect(cat_json["custom_fields"]).not_to have_key("enable_accepted_answers")
      expect(cat_json["category_type_settings"]).to include(
        "solved_topics_auto_close_hours" => 72,
        "notify_on_staff_accept_solved" => false,
        "empty_box_on_unsolved" => false,
        "shared_issues_enabled" => false,
      )
      expect(category.reload.solved_category_setting).to have_attributes(
        enable_accepted_answers: true,
        auto_close_hours: 72,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: false,
        shared_issues_enabled: false,
      )
    end

    it "can remove the support type from the category" do
      Categories::Configure.call(
        guardian: admin.guardian,
        params: {
          category_type: "support",
          category_id: category.id,
        },
      )

      expect(category.enable_accepted_answers?).to eq(true)
      put "/categories/#{category.id}.json", params: { category_types: ["discussion"] }

      expect(response.status).to eq(200)
      cat_json = response.parsed_body["category"]
      expect(cat_json["category_types"].keys).not_to include("support")
      expect(cat_json["category_types"].keys).to include("discussion")
      expect(cat_json["enable_accepted_answers"]).to eq(false)
      expect(cat_json["custom_fields"]).not_to have_key("enable_accepted_answers")

      expect(category.reload.category_types.keys).not_to include(:support)
      expect(category.reload.category_types.keys).to include(:discussion)
      expect(category.enable_accepted_answers?).to eq(false)
    end

    it "ignores legacy solved custom fields without storing them" do
      put "/categories/#{category.id}.json",
          params: {
            custom_fields: {
              enable_accepted_answers: "true",
              solved_topics_auto_close_hours: "12",
              unrelated_field: "keep",
            },
          }

      expect(response.status).to eq(200)
      expect(CategoryCustomField.where(category:).pluck(:name, :value)).to contain_exactly(
        %w[unrelated_field keep],
      )
      expect(category.reload.solved_category_setting).to be_nil
    end
  end
end
