# frozen_string_literal: true

module DiscourseSolved
  class CategorySetting < ActiveRecord::Base
    self.table_name = "discourse_solved_category_settings"

    belongs_to :category, inverse_of: :solved_category_setting

    validates :category, presence: true
    validates :category_id, uniqueness: true, allow_nil: true
    validates :enable_accepted_answers,
              :notify_on_staff_accept_solved,
              :empty_box_on_unsolved,
              :shared_issues_enabled,
              inclusion: {
                in: [true, false],
              }
    validates :auto_close_hours,
              numericality: {
                only_integer: true,
                greater_than_or_equal_to: 0,
                less_than_or_equal_to: DiscourseSolved::MAX_AUTO_CLOSE_HOURS,
              }

    after_commit :invalidate_caches

    private

    def invalidate_caches
      # Already inside after_commit, so bypass DB.after_commit deferral.
      DiscourseSolved::AcceptedAnswerCache.reset_accepted_answer_cache(after_commit: false)
      Discourse.cache.delete(DiscourseSolved::ADMIN_DASHBOARD_KPI_ENABLED_CACHE_KEY)
      Discourse.cache.delete(DiscourseSolved::AdminDashboardSupport::AVAILABILITY_CACHE_KEY)
      Site.clear_cache
      Site.clear_anon_cache!
    end
  end
end

# == Schema Information
#
# Table name: discourse_solved_category_settings
#
#  id                            :bigint           not null, primary key
#  auto_close_hours              :integer          default(0), not null
#  empty_box_on_unsolved         :boolean          default(FALSE), not null
#  enable_accepted_answers       :boolean          default(FALSE), not null
#  notify_on_staff_accept_solved :boolean          default(FALSE), not null
#  shared_issues_enabled         :boolean          default(TRUE), not null
#  created_at                    :datetime         not null
#  updated_at                    :datetime         not null
#  category_id                   :integer          not null
#
# Indexes
#
#  index_discourse_solved_category_settings_on_category_id  (category_id) UNIQUE
#
