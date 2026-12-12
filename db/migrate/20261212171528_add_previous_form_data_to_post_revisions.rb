# frozen_string_literal: true
class AddPreviousFormDataToPostRevisions < ActiveRecord::Migration[8.0]
  def change
    add_column :post_revisions, :previous_form_data, :jsonb
  end
end
