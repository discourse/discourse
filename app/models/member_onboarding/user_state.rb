# frozen_string_literal: true

module MemberOnboarding
  class UserState < ActiveRecord::Base
    self.table_name = "member_onboarding_user_states"

    belongs_to :user
  end
end

# == Schema Information
#
# Table name: member_onboarding_user_states
#
#  id             :bigint           not null, primary key
#  clicked_all_at :datetime
#  completed_at   :datetime
#  dismissed_at   :datetime
#  minimized      :boolean          default(FALSE), not null
#  seen_at        :datetime
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  user_id        :bigint           not null
#
# Indexes
#
#  index_member_onboarding_user_states_on_seen_at  (seen_at)
#  index_member_onboarding_user_states_on_user_id  (user_id) UNIQUE
#
