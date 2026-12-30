# frozen_string_literal: true
class AddAdminGrantPendingEmailToInvitedUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :invited_users, :admin_grant_pending_email, :string
  end
end
