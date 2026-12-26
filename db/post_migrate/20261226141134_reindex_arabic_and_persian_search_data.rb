# frozen_string_literal: true

class ReindexArabicAndPersianSearchData < ActiveRecord::Migration[8.1]
  # `search_normalize_arabic` is enabled by default for these locales, so rows that were
  # indexed without it have to be picked up by Jobs::ReindexSearch.
  def up
    %w[category tag topic post user].each { |table| execute <<~SQL }
      UPDATE #{table}_search_data
      SET version = 0
      WHERE locale IN ('ar', 'fa_IR')
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
