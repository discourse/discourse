# frozen_string_literal: true

require_relative "../../db/migrate/20261221064616_migrate_solved_category_custom_fields_to_category_settings"

RSpec.describe MigrateSolvedCategoryCustomFieldsToCategorySettings do
  before do
    @original_verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    DiscourseSolved::CategorySetting.delete_all
  end

  after { ActiveRecord::Migration.verbose = @original_verbose }

  def insert_custom_field(category_id, name, value)
    DB.exec(<<~SQL, category_id:, name:, value:)
        INSERT INTO category_custom_fields (category_id, name, value, created_at, updated_at)
        VALUES (:category_id, :name, :value, NOW(), NOW())
      SQL
  end

  it "migrates single-row settings, defaults, false values, and auto_close_hours while skipping unrelated categories and orphans" do
    full_cat = Fabricate(:category)
    false_cat = Fabricate(:category)
    shared_disabled_cat = Fabricate(:category)
    auto_close_only_cat = Fabricate(:category)
    untouched_cat = Fabricate(:category)
    orphan_category_id = Category.maximum(:id).to_i + 99_999

    insert_custom_field(full_cat.id, "enable_accepted_answers", "true")
    insert_custom_field(full_cat.id, "notify_on_staff_accept_solved", "true")
    insert_custom_field(full_cat.id, "empty_box_on_unsolved", "true")
    insert_custom_field(full_cat.id, "enable_shared_issues", "true")
    insert_custom_field(full_cat.id, "solved_topics_auto_close_hours", "48")

    insert_custom_field(false_cat.id, "enable_accepted_answers", "false")
    insert_custom_field(false_cat.id, "notify_on_staff_accept_solved", "false")
    insert_custom_field(false_cat.id, "empty_box_on_unsolved", "false")
    insert_custom_field(false_cat.id, "solved_topics_auto_close_hours", "0")

    insert_custom_field(shared_disabled_cat.id, "enable_accepted_answers", "true")
    insert_custom_field(shared_disabled_cat.id, "enable_shared_issues", "false")

    insert_custom_field(auto_close_only_cat.id, "solved_topics_auto_close_hours", "72")

    insert_custom_field(untouched_cat.id, "unrelated_plugin_field", "true")
    insert_custom_field(orphan_category_id, "enable_accepted_answers", "true")

    described_class.new.up

    expect(DiscourseSolved::CategorySetting.find_by(category_id: full_cat.id)).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: true,
      empty_box_on_unsolved: true,
      shared_issues_enabled: true,
      auto_close_hours: 48,
    )
    expect(DiscourseSolved::CategorySetting.find_by(category_id: false_cat.id)).to have_attributes(
      enable_accepted_answers: false,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      shared_issues_enabled: true,
      auto_close_hours: 0,
    )
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: shared_disabled_cat.id),
    ).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      shared_issues_enabled: false,
      auto_close_hours: 0,
    )
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: auto_close_only_cat.id),
    ).to have_attributes(
      enable_accepted_answers: false,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      shared_issues_enabled: true,
      auto_close_hours: 72,
    )
    expect(DiscourseSolved::CategorySetting.find_by(category_id: untouched_cat.id)).to be_nil
    expect(DiscourseSolved::CategorySetting.find_by(category_id: orphan_category_id)).to be_nil

    # Old processes still read the custom fields until they stop.
    expect(
      CategoryCustomField.where(category_id: full_cat.id, name: "enable_accepted_answers").count,
    ).to eq(1)

    # Re-running is idempotent.
    expect { described_class.new.up }.not_to change { DiscourseSolved::CategorySetting.count }
  end

  it "handles duplicate rows and edge auto_close_hours values according to live semantics" do
    dup_mixed_cat = Fabricate(:category)
    dup_true_true_cat = Fabricate(:category)
    dup_shared_false_cat = Fabricate(:category)
    huge_hours_cat = Fabricate(:category)
    invalid_hours_cat = Fabricate(:category)
    negative_hours_cat = Fabricate(:category)
    null_values_cat = Fabricate(:category)

    # Duplicate enable_accepted_answers with any 'true' => true; duplicate notify/empty_box => false
    insert_custom_field(dup_mixed_cat.id, "enable_accepted_answers", "false")
    insert_custom_field(dup_mixed_cat.id, "enable_accepted_answers", "true")
    insert_custom_field(dup_mixed_cat.id, "notify_on_staff_accept_solved", "true")
    insert_custom_field(dup_mixed_cat.id, "notify_on_staff_accept_solved", "false")
    insert_custom_field(dup_mixed_cat.id, "empty_box_on_unsolved", "true")
    insert_custom_field(dup_mixed_cat.id, "empty_box_on_unsolved", "false")
    insert_custom_field(dup_mixed_cat.id, "solved_topics_auto_close_hours", "12")
    insert_custom_field(dup_mixed_cat.id, "solved_topics_auto_close_hours", "96")

    # Even duplicate ("true", "true") evaluates to false for Category#notify/empty_box (Array != "true")
    insert_custom_field(dup_true_true_cat.id, "enable_accepted_answers", "true")
    insert_custom_field(dup_true_true_cat.id, "enable_accepted_answers", "true")
    insert_custom_field(dup_true_true_cat.id, "notify_on_staff_accept_solved", "true")
    insert_custom_field(dup_true_true_cat.id, "notify_on_staff_accept_solved", "true")
    insert_custom_field(dup_true_true_cat.id, "empty_box_on_unsolved", "true")
    insert_custom_field(dup_true_true_cat.id, "empty_box_on_unsolved", "true")

    # Duplicate ("false", "false") for shared_issues => true (Array != "false")
    insert_custom_field(dup_shared_false_cat.id, "enable_shared_issues", "false")
    insert_custom_field(dup_shared_false_cat.id, "enable_shared_issues", "false")

    # Overflowing / huge auto_close_hours gets capped at MAX_AUTO_CLOSE_HOURS (175316)
    insert_custom_field(
      huge_hours_cat.id,
      "solved_topics_auto_close_hours",
      "999999999999999999999",
    )
    insert_custom_field(invalid_hours_cat.id, "solved_topics_auto_close_hours", "not_a_number")
    insert_custom_field(negative_hours_cat.id, "solved_topics_auto_close_hours", "-10")
    insert_custom_field(null_values_cat.id, "enable_accepted_answers", nil)
    insert_custom_field(null_values_cat.id, "enable_shared_issues", nil)
    insert_custom_field(null_values_cat.id, "solved_topics_auto_close_hours", nil)

    described_class.new.up

    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: dup_mixed_cat.id),
    ).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      shared_issues_enabled: true,
      auto_close_hours: 96,
    )
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: dup_true_true_cat.id),
    ).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
    )
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: dup_shared_false_cat.id),
    ).to have_attributes(shared_issues_enabled: true)
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: huge_hours_cat.id),
    ).to have_attributes(auto_close_hours: DiscourseSolved::MAX_AUTO_CLOSE_HOURS)
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: invalid_hours_cat.id),
    ).to have_attributes(auto_close_hours: 0)
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: negative_hours_cat.id),
    ).to have_attributes(auto_close_hours: 0)
    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: null_values_cat.id),
    ).to have_attributes(
      enable_accepted_answers: false,
      shared_issues_enabled: true,
      auto_close_hours: 0,
    )
  end
end
