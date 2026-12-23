# frozen_string_literal: true

require_relative "../../db/post_migrate/20261221081900_backfill_solved_category_settings_from_custom_fields"

RSpec.describe BackfillSolvedCategorySettingsFromCustomFields do
  before do
    @original_verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
    DiscourseSolved::CategorySetting.delete_all
  end

  after { ActiveRecord::Migration.verbose = @original_verbose }

  def insert_custom_field(category_id, name, value, updated_at:)
    DB.exec(<<~SQL, category_id:, name:, value:, updated_at:)
        INSERT INTO category_custom_fields (category_id, name, value, created_at, updated_at)
        VALUES (:category_id, :name, :value, :updated_at, :updated_at)
      SQL
  end

  it "applies newer legacy rows, preserves newer settings, and creates rows for categories without settings" do
    stale_setting_cat = Fabricate(:category)
    newer_setting_cat = Fabricate(:category)
    missing_setting_cat = Fabricate(:category)
    orphan_category_id = Category.maximum(:id).to_i + 99_999

    old_time = 10.minutes.ago
    recent_time = 2.minutes.ago

    # Category where an old process updated legacy custom fields after the setting row existed.
    stale_setting =
      DiscourseSolved::CategorySetting.create!(
        category: stale_setting_cat,
        enable_accepted_answers: false,
        notify_on_staff_accept_solved: false,
        empty_box_on_unsolved: false,
        shared_issues_enabled: true,
        auto_close_hours: 12,
      )
    stale_setting.update_columns(created_at: old_time, updated_at: old_time)

    insert_custom_field(
      stale_setting_cat.id,
      "enable_accepted_answers",
      "true",
      updated_at: recent_time,
    )
    insert_custom_field(
      stale_setting_cat.id,
      "notify_on_staff_accept_solved",
      "true",
      updated_at: recent_time,
    )
    insert_custom_field(stale_setting_cat.id, "empty_box_on_unsolved", "true", updated_at: old_time)
    insert_custom_field(
      stale_setting_cat.id,
      "enable_shared_issues",
      "false",
      updated_at: recent_time,
    )
    insert_custom_field(
      stale_setting_cat.id,
      "solved_topics_auto_close_hours",
      "72",
      updated_at: recent_time,
    )

    # Category where a new process updated CategorySetting after the legacy custom fields.
    newer_setting =
      DiscourseSolved::CategorySetting.create!(
        category: newer_setting_cat,
        enable_accepted_answers: false,
        notify_on_staff_accept_solved: true,
        empty_box_on_unsolved: false,
        shared_issues_enabled: false,
        auto_close_hours: 96,
      )
    newer_setting.update_columns(created_at: old_time, updated_at: recent_time)

    insert_custom_field(
      newer_setting_cat.id,
      "enable_accepted_answers",
      "true",
      updated_at: old_time,
    )
    insert_custom_field(
      newer_setting_cat.id,
      "solved_topics_auto_close_hours",
      "24",
      updated_at: old_time,
    )

    # Category created/configured by an old process with no CategorySetting row yet.
    insert_custom_field(
      missing_setting_cat.id,
      "enable_accepted_answers",
      "true",
      updated_at: recent_time,
    )
    insert_custom_field(
      missing_setting_cat.id,
      "solved_topics_auto_close_hours",
      "48",
      updated_at: recent_time,
    )

    # Orphan category_id should still be skipped.
    insert_custom_field(
      orphan_category_id,
      "enable_accepted_answers",
      "true",
      updated_at: recent_time,
    )

    described_class.new.up

    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: stale_setting_cat.id),
    ).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: true,
      empty_box_on_unsolved: true,
      shared_issues_enabled: false,
      auto_close_hours: 72,
    )

    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: newer_setting_cat.id),
    ).to have_attributes(
      enable_accepted_answers: false,
      notify_on_staff_accept_solved: true,
      empty_box_on_unsolved: false,
      shared_issues_enabled: false,
      auto_close_hours: 96,
    )

    expect(
      DiscourseSolved::CategorySetting.find_by(category_id: missing_setting_cat.id),
    ).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      shared_issues_enabled: true,
      auto_close_hours: 48,
    )

    expect(DiscourseSolved::CategorySetting.find_by(category_id: orphan_category_id)).to be_nil

    # Deleting legacy rows is left to DeleteLegacySolvedCategoryCustomFields.
    expect(
      CategoryCustomField.where(
        category_id: stale_setting_cat.id,
        name: "enable_accepted_answers",
      ).count,
    ).to eq(1)

    # Re-running is idempotent and does not overwrite subsequent edits.
    stale_setting.reload.update!(auto_close_hours: 120)
    expect { described_class.new.up }.not_to change { DiscourseSolved::CategorySetting.count }
    expect(stale_setting.reload.auto_close_hours).to eq(120)
  end

  it "resolves duplicate rows and unusual auto close hours like the pre-deploy migration" do
    duplicates = Fabricate(:category)
    duplicate_shared_false = Fabricate(:category)
    huge_hours = Fabricate(:category)
    invalid_hours = Fabricate(:category)
    now = Time.zone.now

    %w[enable_accepted_answers notify_on_staff_accept_solved empty_box_on_unsolved].each do |name|
      insert_custom_field(duplicates.id, name, "true", updated_at: now)
      insert_custom_field(duplicates.id, name, "false", updated_at: now)
    end
    insert_custom_field(duplicates.id, "solved_topics_auto_close_hours", "12", updated_at: now)
    insert_custom_field(duplicates.id, "solved_topics_auto_close_hours", "96", updated_at: now)
    2.times do
      insert_custom_field(
        duplicate_shared_false.id,
        "enable_shared_issues",
        "false",
        updated_at: now,
      )
    end
    insert_custom_field(huge_hours.id, "solved_topics_auto_close_hours", "9" * 21, updated_at: now)
    insert_custom_field(invalid_hours.id, "solved_topics_auto_close_hours", "nope", updated_at: now)

    described_class.new.up

    expect(duplicates.reload.solved_category_setting).to have_attributes(
      enable_accepted_answers: true,
      notify_on_staff_accept_solved: false,
      empty_box_on_unsolved: false,
      auto_close_hours: 96,
    )
    expect(duplicate_shared_false.reload.solved_category_setting.shared_issues_enabled).to eq(true)
    expect(huge_hours.reload.solved_category_setting.auto_close_hours).to eq(
      DiscourseSolved::MAX_AUTO_CLOSE_HOURS,
    )
    expect(invalid_hours.reload.solved_category_setting.auto_close_hours).to eq(0)
  end
end
