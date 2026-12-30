# frozen_string_literal: true
class AddAdminConfirmedAtToInvites < ActiveRecord::Migration[8.1]
  def change
    add_column :invites, :admin_confirmed_at, :datetime
  end
end
