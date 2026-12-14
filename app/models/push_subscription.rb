# frozen_string_literal: true

class PushSubscription < ActiveRecord::Base
  belongs_to :user
  belongs_to :user_auth_token, optional: true

  # Bulk token deletions skip callbacks and can leave orphaned subscriptions.
  scope :with_unexpired_login, -> { where(user_auth_token_id: UserAuthToken.unexpired.select(:id)) }
  scope :newest_registration_first, -> { order(updated_at: :desc, id: :desc) }

  # jsonb rejects \u0000, which legacy rows can still hold
  scope :with_endpoint,
        ->(endpoint) do
          where(
            "CASE WHEN strpos(data, '\\u0000') = 0 THEN data::jsonb ->> 'endpoint' END = ?",
            endpoint,
          )
        end

  def self.validate_endpoint!(endpoint)
    raise Discourse::InvalidParameters.new(:endpoint) if !endpoint.is_a?(String) || endpoint.blank?
  end

  def opt_in_id
    parsed_data["opt_in_id"]
  end

  def parsed_data
    JSON.parse(data)
  end
end

# == Schema Information
#
# Table name: push_subscriptions
#
#  id                 :bigint           not null, primary key
#  data               :string           not null
#  error_count        :integer          default(0), not null
#  first_error_at     :datetime
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  user_auth_token_id :integer
#  user_id            :integer          not null
#
# Indexes
#
#  index_push_subscriptions_on_user_auth_token_id  (user_auth_token_id) WHERE (user_auth_token_id IS NOT NULL)
#  index_push_subscriptions_on_user_id             (user_id)
#
