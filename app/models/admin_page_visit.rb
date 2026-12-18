# frozen_string_literal: true

# Spike: admin pages an admin visited, for the new admin navigation's History.
class AdminPageVisit < ActiveRecord::Base
  include AdminPage

  KEEP_DAYS = 30
  MAX_PER_USER = 500

  belongs_to :user

  def self.record!(user, attributes)
    last = where(user:).order(:id).last
    return last.tap(&:touch) if last&.url == attributes[:url]

    create!(user:, **attributes).tap { prune!(user) }
  end

  def self.prune!(user)
    visits = where(user:)
    visits.where(created_at: ...KEEP_DAYS.days.ago).delete_all
    keep = visits.order(id: :desc).limit(MAX_PER_USER).select(:id)
    visits.where.not(id: keep).delete_all
  end
end

# == Schema Information
#
# Table name: admin_page_visits
#
#  id         :bigint           not null, primary key
#  icon       :string(50)       default(""), not null
#  title      :string(200)      not null
#  url        :string(1000)     not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :integer          not null
#
# Indexes
#
#  index_admin_page_visits_on_user_id_and_created_at  (user_id,created_at)
#
