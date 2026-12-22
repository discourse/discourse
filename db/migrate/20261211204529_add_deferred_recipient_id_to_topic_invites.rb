# frozen_string_literal: true

class AddDeferredRecipientIdToTopicInvites < ActiveRecord::Migration[8.0]
  def change
    add_column :topic_invites, :deferred_recipient_id, :integer
  end
end
