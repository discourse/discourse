# frozen_string_literal: true

class AdminPageVisit < ActiveRecord::Base
  include AdminPage

  KEEP_DAYS = 30
  MAX_PER_USER = 500

  belongs_to :user

  validates :i18n_key, presence: true, length: { maximum: 200 }
  validates :dynamic_title, length: { maximum: 100 }, allow_nil: true

  def as_page_json
    { url:, i18n_key:, dynamic_title:, icon:, at: updated_at }
  end

  def self.record_pageview(user_id:, url:, i18n_key:, occurred_at:, dynamic_title: nil)
    return unless url.is_a?(String)
    uri = UrlHelper.relaxed_parse(url)
    return unless uri.is_a?(URI::HTTP) && uri.host == Discourse.current_hostname
    return unless uri.path.start_with?("#{Discourse.base_path}/admin")

    path = uri.request_uri.delete_prefix(Discourse.base_path)
    return if uri.path == "#{Discourse.base_path}/admin/history"
    path += "##{uri.fragment}" if uri.fragment
    return unless path.length <= 1000 && AdminPage::URL_FORMAT.match?(path)

    icon = AdminFeatures.icon_for_page(i18n_key)
    return unless icon

    transaction do
      user = User.staff.select(:id).lock.find_by(id: user_id)
      next unless user
      next if occurred_at.to_f <= Discourse.redis.get("admin_history_cleared:#{user_id}").to_f

      record!(
        user,
        url: path,
        i18n_key:,
        dynamic_title:,
        icon:,
        created_at: occurred_at,
        updated_at: occurred_at,
      )
    end
  end

  def self.clear!(user)
    user.with_lock do
      # A pageview received before Clear can still be waiting in the deferred queue.
      Discourse.redis.setex("admin_history_cleared:#{user.id}", 1.day.to_i, Time.now.to_f)
      where(user:).delete_all
    end
  end

  def self.record!(user, attributes)
    visits = where(user:)
    last = visits.order(:id).last
    if last&.url == attributes[:url]
      last.update!(
        dynamic_title: attributes[:dynamic_title],
        updated_at: attributes[:updated_at] || Time.current,
      )
      return last
    end

    create!(user:, **attributes).tap do
      keep =
        visits
          .where(created_at: KEEP_DAYS.days.ago..)
          .order(id: :desc)
          .limit(MAX_PER_USER)
          .select(:id)
      visits.where.not(id: keep).delete_all
    end
  end
end

# == Schema Information
#
# Table name: admin_page_visits
#
#  id            :bigint           not null, primary key
#  dynamic_title :string(100)
#  i18n_key      :string(200)      not null
#  icon          :string(50)       default(""), not null
#  url           :string(1000)     not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  user_id       :integer          not null
#
# Indexes
#
#  index_admin_page_visits_on_user_id_and_created_at  (user_id,created_at)
#
