# frozen_string_literal: true
class AddShowDiscussionToBlogInstances < ActiveRecord::Migration[8.1]
  def change
    add_column :blog_instances, :show_discussion, :boolean, null: false, default: true
  end
end
