# frozen_string_literal: true

class AddAuthorGroupIdToBlogPublications < ActiveRecord::Migration[8.1]
  def change
    add_column :blog_publications, :author_group_id, :integer
  end
end
