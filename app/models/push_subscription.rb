# frozen_string_literal: true

class PushSubscription < ActiveRecord::Base
  MAX_DATA_BYTES = 64.kilobytes

  belongs_to :user
<<<<<<< refs/backport/target
=======
  belongs_to :user_auth_token, optional: true

  # Bulk token deletions skip callbacks and can leave orphaned subscriptions.
  scope :with_unexpired_login, -> { where(user_auth_token_id: UserAuthToken.unexpired.select(:id)) }
  scope :within_size_limit,
        -> { where("octet_length(push_subscriptions.data) <= ?", MAX_DATA_BYTES) }
  scope :oversized, -> { where("octet_length(push_subscriptions.data) > ?", MAX_DATA_BYTES) }
>>>>>>> refs/backport/source

  def parsed_data
    JSON.parse(data)
  end
end

# == Schema Information
#
# Table name: push_subscriptions
#
#  id             :bigint           not null, primary key
#  data           :string           not null
#  error_count    :integer          default(0), not null
#  first_error_at :datetime
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  user_id        :integer          not null
#
