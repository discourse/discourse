# frozen_string_literal: true

class AddAuthorToBlogPublications < ActiveRecord::Migration[8.1]
  def change
    add_column :blog_publications, :author_user_id, :integer
    add_column :blog_publications, :author_group_id, :integer
  end
end
