# frozen_string_literal: true

require_dependency "site"

describe Site do
  fab!(:category)
  let(:guardian) { Guardian.new }

  before { SiteSetting.show_filter_by_solved_status = true }

  it "serializes enable_accepted_answers and the legacy custom_fields compat key for categories" do
    category.enable_accepted_answers = true
    category.save!

    parsed = JSON.parse(Site.json_for(guardian))
    serialized_category = parsed["categories"].find { |cat| cat["id"] == category.id }

    expect(serialized_category["enable_accepted_answers"]).to eq(true)
    expect(serialized_category["custom_fields"]).to include("enable_accepted_answers" => "true")
  end

  it "sets enable_accepted_answers to false and omits the compat key for non-solved categories" do
    parsed = JSON.parse(Site.json_for(guardian))
    serialized_category = parsed["categories"].find { |cat| cat["id"] == category.id }

    expect(serialized_category["enable_accepted_answers"]).to eq(false)
    expect(serialized_category.dig("custom_fields", "enable_accepted_answers")).to be_nil
  end

  it "reads committed DB rows instead of a stale process-local cache when rebuilding all_categories_cache" do
    expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(false)

    # Simulate another worker committing before this process receives the MessageBus clear.
    DB.exec(<<~SQL, category_id: category.id)
      INSERT INTO discourse_solved_category_settings (
        category_id, enable_accepted_answers, notify_on_staff_accept_solved,
        empty_box_on_unsolved, shared_issues_enabled, auto_close_hours,
        created_at, updated_at
      )
      VALUES (:category_id, TRUE, FALSE, FALSE, TRUE, 0, NOW(), NOW())
    SQL

    expect(DiscourseSolved::AcceptedAnswerCache.allowed?(category.id)).to eq(false)

    Site.clear_cache
    Site.clear_anon_cache!
    parsed = JSON.parse(Site.json_for(guardian))
    serialized_category = parsed["categories"].find { |cat| cat["id"] == category.id }

    expect(serialized_category["enable_accepted_answers"]).to eq(true)
    expect(serialized_category["custom_fields"]).to include("enable_accepted_answers" => "true")
  end

  it "strips stale legacy custom fields when solved_enabled is false" do
    CategoryCustomField.create!(
      category:,
      name: DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
      value: "true",
    )
    Site.preloaded_category_custom_fields << DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD
    SiteSetting.solved_enabled = false

    Site.clear_cache
    Site.clear_anon_cache!
    parsed = JSON.parse(Site.json_for(guardian))
    serialized_category = parsed["categories"].find { |cat| cat["id"] == category.id }

    expect(serialized_category.dig("custom_fields", "enable_accepted_answers")).to be_nil
  ensure
    Site.preloaded_category_custom_fields.delete(
      DiscourseSolved::ENABLE_ACCEPTED_ANSWERS_CUSTOM_FIELD,
    )
  end
end
