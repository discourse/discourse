# frozen_string_literal: true

require_relative "../../db/post_migrate/20261203194424_backfill_removed_documentation_category_types"
require_relative "../../db/post_migrate/20261210044650_backfill_topic_backed_documentation_category_types"

RSpec.describe BackfillTopicBackedDocumentationCategoryTypes do
  let(:documentation_type) { Documentation::Categories::Types::Documentation }

  def run_migration
    migration = described_class.new
    migration.suppress_messages { migration.up }
  end

  it "recognizes an existing topic-backed Documentation category without changing its index" do
    index = Fabricate(:documentation_index)
    index_topic_id = index.index_topic_id
    SiteSetting.documentation_enabled = true
    SiteSetting.documentation_index_editor = true

    2.times { run_migration }

    expect(documentation_type.find_matches).to contain_exactly(index.category)
    expect(
      CategoryCustomField.where(
        category: index.category,
        name: documentation_type::CUSTOM_FIELD,
      ).pluck(:value),
    ).to eq(["t"])
    expect(index.reload.index_topic_id).to eq(index_topic_id)
  end

  it "preserves existing memberships and removals backfilled from staff action history" do
    configured = Fabricate(:documentation_index)
    configured.category.upsert_custom_fields(documentation_type::CUSTOM_FIELD => true)
    opted_out = Fabricate(:documentation_index)
    opted_out.category.upsert_custom_fields(documentation_type::CUSTOM_FIELD => false)
    previously_removed = Fabricate(:documentation_index)
    StaffActionLogger.new(Fabricate(:admin)).log_custom(
      "unconfigure_category_type",
      category_id: previously_removed.category_id,
      category_type: "documentation",
    )
    removal_migration = BackfillRemovedDocumentationCategoryTypes.new
    removal_migration.suppress_messages { removal_migration.up }

    run_migration

    expect(
      CategoryCustomField.where(name: documentation_type::CUSTOM_FIELD).pluck(:category_id, :value),
    ).to contain_exactly(
      [configured.category_id, "t"],
      [opted_out.category_id, "f"],
      [previously_removed.category_id, "f"],
    )
  end

  it "skips visual indexes, disabled indexes, and unavailable index topics" do
    Fabricate(:documentation_index, index_topic_id: -1)
    Documentation::Index.create!(category: Fabricate(:category))
    deleted_topic = Fabricate(:documentation_index)
    deleted_topic.index_topic.update_columns(deleted_at: Time.current)
    moved_topic = Fabricate(:documentation_index)
    moved_topic.index_topic.update_columns(category_id: Fabricate(:category).id)

    run_migration

    expect(CategoryCustomField.where(name: documentation_type::CUSTOM_FIELD)).to be_empty
  end
end
