# frozen_string_literal: true

# Spike: admin pages an admin starred, for the new admin navigation's Favorites.
class AdminFavoritePage < ActiveRecord::Base
  include AdminPage

  MAX_PER_USER = 50

  # Every admin starts with these. They can remove
  # them; once seeded, removed ones don't come back.
  SEEDED_CUSTOM_FIELD = "admin_favorites_seeded"
  SEEDS = [
    { url: "/admin/features/dashboard/highlights", item: "dashboard", icon: "gauge-high" },
    { url: "/admin/features/review/queue", item: "review", icon: "flag" },
    {
      url: "/admin/plugins/discourse-workflows/workflows",
      item: "workflows",
      icon: "code-branch",
      plugin: "discourse-workflows",
    },
  ]
  # Seeds that were dropped (PM 420271 post 223); admins who were given them
  # lose them once, unless they've added them back since.
  RETIRED_SEEDS = %w[/admin/features/users /admin/features/groups /admin/features/categories]

  belongs_to :user

  validates :title, presence: true, length: { maximum: 200 }
  validates :url, uniqueness: { scope: :user_id }
  validate :within_limit, on: :create

  def self.reorder!(user, urls)
    transaction do
      where(user:).find_each do |page|
        page.update_columns(position: urls.index(page.url) || urls.size)
      end
    end
  end

  # Gives an admin the seeds they haven't been offered yet, after their own
  # favorites. Removed seeds don't come back; seeds added later do arrive once,
  # a plugin's when it's on.
  def self.seed!(user)
    return if !user.admin?

    offered = offered_seeds(user)
    fresh = SEEDS.reject { offered.include?(_1[:url]) || !available?(_1) }
    retired = offered & RETIRED_SEEDS
    return if fresh.empty? && retired.empty?

    transaction do
      where(user:, url: retired).delete_all if retired.present?
      offset = where(user:).maximum(:position).to_i
      fresh.each_with_index do |seed, index|
        title = I18n.t("admin_js.admin.new_navigation.registry.items.#{seed[:item]}.name")
        where(user:, url: seed[:url]).first_or_create!(
          title:,
          icon: seed[:icon],
          position: offset + index + 1,
        )
      end
      user.custom_fields[SEEDED_CUSTOM_FIELD] = (offered - retired + fresh.map { _1[:url] }).join(
        ",",
      )
      user.save_custom_fields
    end
  end

  # The seed URLs this admin was given. Before seeds were listed, the field
  # was `true` for the first three: Review, Users and Groups.
  def self.offered_seeds(user)
    value = user.custom_fields[SEEDED_CUSTOM_FIELD].to_s
    return [] if value.blank?
    if value.include?("/")
      value.split(",")
    else
      %w[/admin/features/review/queue /admin/features/users /admin/features/groups]
    end
  end

  def self.available?(seed)
    !seed[:plugin] || Discourse.plugins_by_name[seed[:plugin]]&.enabled?
  end
  private_class_method :available?

  private

  def within_limit
    if AdminFavoritePage.where(user_id:).count >= MAX_PER_USER
      errors.add(:base, I18n.t("admin_favorite_pages.too_many", count: MAX_PER_USER))
    end
  end
end

# == Schema Information
#
# Table name: admin_favorite_pages
#
#  id         :bigint           not null, primary key
#  icon       :string(50)       default(""), not null
#  position   :integer          default(0), not null
#  title      :string(200)      not null
#  url        :string(1000)     not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :integer          not null
#
# Indexes
#
#  index_admin_favorite_pages_on_user_id_and_url  (user_id,url) UNIQUE
#
