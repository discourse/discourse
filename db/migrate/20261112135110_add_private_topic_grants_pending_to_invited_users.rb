# frozen_string_literal: true

class AddPrivateTopicGrantsPendingToInvitedUsers < ActiveRecord::Migration[8.0]
  def change
    add_column :invited_users, :private_topic_grants_pending, :boolean, default: false, null: false
  end
end
