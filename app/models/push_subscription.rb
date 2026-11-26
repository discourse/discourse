# frozen_string_literal: true

class PushSubscription < ActiveRecord::Base
  MAX_ENDPOINT_BYTES = 2048

  belongs_to :user
  belongs_to :user_auth_token, optional: true

  # Bulk token deletions skip callbacks and can leave orphaned subscriptions.
  scope :with_unexpired_login, -> { where(user_auth_token_id: UserAuthToken.unexpired.select(:id)) }

  # repeats the partial index predicate, otherwise the planner can't use the index
  scope :with_endpoint,
        ->(endpoint) do
          where(
            "strpos(data, '\\u0000') = 0 AND data::jsonb ->> 'endpoint' = ? AND octet_length(data::jsonb ->> 'endpoint') <= ?",
            endpoint,
            MAX_ENDPOINT_BYTES,
          )
        end

  def self.validate_endpoint!(endpoint)
    if !endpoint.is_a?(String) || endpoint.blank? || endpoint.bytesize > MAX_ENDPOINT_BYTES
      raise Discourse::InvalidParameters.new(:endpoint)
    end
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
#  index_push_subscriptions_on_endpoint            ((((data)::jsonb ->> 'endpoint'::text))) WHERE ((strpos((data)::text, '\u0000'::text) = 0) AND (octet_length(((data)::jsonb ->> 'endpoint'::text)) <= 2048))
#  index_push_subscriptions_on_user_auth_token_id  (user_auth_token_id) WHERE (user_auth_token_id IS NOT NULL)
#  index_push_subscriptions_on_user_id             (user_id)
#
