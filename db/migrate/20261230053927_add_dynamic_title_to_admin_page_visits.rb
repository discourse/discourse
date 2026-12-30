# frozen_string_literal: true

class AddDynamicTitleToAdminPageVisits < ActiveRecord::Migration[8.1]
  def change
    add_column :admin_page_visits, :dynamic_title, :string, limit: 100
  end
end
