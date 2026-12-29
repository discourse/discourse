# frozen_string_literal: true
class AddEmailLevelWhenAssignedToUserOptions < ActiveRecord::Migration[8.1]
  def change
    add_column :user_options, :email_level_when_assigned, :integer
  end
end
