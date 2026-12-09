# frozen_string_literal: true

module MemberOnboarding
  class UserItem < ActiveRecord::Base
    self.table_name = "member_onboarding_user_items"

    belongs_to :user
    belongs_to :item, class_name: "MemberOnboarding::Item", optional: true

    scope :completed, -> { where.not(completed_at: nil) }

    def toggle(completed, now)
      self.completed_at = completed ? now : nil
      self.first_completed_at ||= now if completed
    end

    def click(now)
      self.first_clicked_at ||= now
    end
  end
end

# == Schema Information
#
# Table name: member_onboarding_user_items
#
#  id                 :bigint           not null, primary key
#  completed_at       :datetime
#  first_clicked_at   :datetime
#  first_completed_at :datetime
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  item_id            :bigint           not null
#  user_id            :bigint           not null
#
# Indexes
#
#  index_member_onboarding_user_items_on_item_id              (item_id)
#  index_member_onboarding_user_items_on_user_id_and_item_id  (user_id,item_id) UNIQUE
#
