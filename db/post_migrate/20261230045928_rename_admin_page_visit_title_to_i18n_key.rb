# frozen_string_literal: true

class RenameAdminPageVisitTitleToI18nKey < ActiveRecord::Migration[8.1]
  def change
    # The spike's localized titles can't be mapped back to unique translation keys.
    up_only { execute "DELETE FROM admin_page_visits" }
    rename_column :admin_page_visits, :title, :i18n_key
  end
end
