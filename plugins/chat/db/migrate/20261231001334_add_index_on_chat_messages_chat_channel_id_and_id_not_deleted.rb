# frozen_string_literal: true
class AddIndexOnChatMessagesChatChannelIdAndIdNotDeleted < ActiveRecord::Migration[8.0]
  INDEX_NAME = "idx_chat_messages_chat_channel_id_id_not_deleted"

  disable_ddl_transaction!

  def up
    remove_index :chat_messages, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
    add_index :chat_messages,
              %i[chat_channel_id id],
              name: INDEX_NAME,
              where: "deleted_at IS NULL",
              algorithm: :concurrently
  end

  def down
    remove_index :chat_messages, name: INDEX_NAME, algorithm: :concurrently, if_exists: true
  end
end
