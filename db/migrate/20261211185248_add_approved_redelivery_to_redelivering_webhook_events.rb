# frozen_string_literal: true

class AddApprovedRedeliveryToRedeliveringWebhookEvents < ActiveRecord::Migration[8.1]
  def change
    add_column :redelivering_webhook_events, :approved_redelivery, :jsonb
  end
end
