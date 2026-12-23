# frozen_string_literal: true

# Spike: how often an admin saw a suggestion on Home or Explore (first at
# `created_at`), and whether they opened it from there.
class AdminExploreImpression < ActiveRecord::Base
  SEEN_LIMIT = 5
  MIN_AGE = 24.hours
  MIN_AGE_CLICKED = 48.hours

  belongs_to :user

  # Seen often and long enough to make room for others; one that was clicked
  # stays longer.
  scope :rotated_out,
        -> do
          where(seen_count: SEEN_LIMIT..).where(
            "created_at <= CASE WHEN clicked_at IS NULL THEN ? ELSE ? END::timestamp",
            MIN_AGE.ago,
            MIN_AGE_CLICKED.ago,
          )
        end

  def self.seen!(user, suggestions)
    rows = suggestions.uniq.map { |suggestion| { user_id: user.id, suggestion:, seen_count: 1 } }
    return if rows.empty?

    upsert_all(
      rows,
      unique_by: %i[user_id suggestion],
      on_duplicate:
        Arel.sql(
          "seen_count = admin_explore_impressions.seen_count + 1, updated_at = CURRENT_TIMESTAMP",
        ),
    )
  end

  def self.clicked!(user, suggestion)
    where(user:, suggestion:, clicked_at: nil).update_all(clicked_at: Time.zone.now)
  end
end

# == Schema Information
#
# Table name: admin_explore_impressions
#
#  id         :bigint           not null, primary key
#  clicked_at :datetime
#  seen_count :integer          default(0), not null
#  suggestion :string(100)      not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :integer          not null
#
# Indexes
#
#  index_admin_explore_impressions_on_user_id_and_suggestion  (user_id,suggestion) UNIQUE
#
