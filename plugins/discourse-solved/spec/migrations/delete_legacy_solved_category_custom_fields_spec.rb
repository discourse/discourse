# frozen_string_literal: true

require_relative "../../db/post_migrate/20261221082728_delete_legacy_solved_category_custom_fields"

RSpec.describe DeleteLegacySolvedCategoryCustomFields do
  fab!(:category)

  before do
    @original_verbose = ActiveRecord::Migration.verbose
    ActiveRecord::Migration.verbose = false
  end

  after { ActiveRecord::Migration.verbose = @original_verbose }

  it "deletes the legacy solved custom fields and keeps unrelated ones" do
    %w[
      enable_accepted_answers
      notify_on_staff_accept_solved
      empty_box_on_unsolved
      enable_shared_issues
      solved_topics_auto_close_hours
    ].each { |name| CategoryCustomField.create!(category:, name:, value: "true") }
    unrelated = CategoryCustomField.create!(category:, name: "unrelated_field", value: "kept")

    described_class.new.up

    expect(CategoryCustomField.where(category:).pluck(:id)).to contain_exactly(unrelated.id)
  end
end
