# frozen_string_literal: true

class WidenCategoryLocalizationDescriptions < ActiveRecord::Migration[8.1]
  def up
    change_column :category_localizations, :description, :string, limit: 4000
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
