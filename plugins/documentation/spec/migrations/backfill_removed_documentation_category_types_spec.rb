# frozen_string_literal: true

require_relative "../../db/post_migrate/20261203194424_backfill_removed_documentation_category_types"

RSpec.describe BackfillRemovedDocumentationCategoryTypes do
  it "marks only prior Documentation removals without overriding a saved type" do
    removed, reenabled, legacy = Fabricate.times(3, :category)
    active = Fabricate(:documentation_category)
    logger = StaffActionLogger.new(Fabricate(:admin))
    [removed, reenabled, active].each do |category|
      logger.log_custom(
        "unconfigure_category_type",
        category_id: category.id,
        category_type: "documentation",
      )
    end
    logger.log_custom(
      "configure_category_type",
      category_id: reenabled.id,
      category_type: "documentation",
    )
    logger.log_custom("unconfigure_category_type", category_id: legacy.id, category_type: "events")

    migration = described_class.new
    migration.suppress_messages { 2.times { migration.up } }

    field = Documentation::Categories::Types::Documentation::CUSTOM_FIELD
    expect(CategoryCustomField.where(name: field).pluck(:category_id, :value)).to contain_exactly(
      [removed.id, "f"],
      [active.id, "t"],
    )
  end
end
