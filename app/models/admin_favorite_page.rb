# frozen_string_literal: true

# Spike: admin pages an admin starred, for the new admin navigation's Favorites.
class AdminFavoritePage < ActiveRecord::Base
  include AdminPage

  MAX_PER_USER = 50

  # Every admin starts with these (L1, PM 420271 post 87). They can remove
  # them; once seeded, removed ones don't come back.
  SEEDED_CUSTOM_FIELD = "admin_favorites_seeded"
  SEEDS = [
    { url: "/admin/features/moderation/review", item: "review", icon: "flag" },
    { url: "/admin/features/members/users", item: "users", icon: "users" },
    { url: "/admin/features/members/groups", item: "groups", icon: "user-group" },
  ]

  belongs_to :user

  validates :url, uniqueness: { scope: :user_id }
  validate :within_limit, on: :create

  def self.reorder!(user, urls)
    transaction do
      where(user:).find_each do |page|
        page.update_columns(position: urls.index(page.url) || urls.size)
      end
    end
  end

  def self.seed!(user)
    return if !user.admin? || user.custom_fields[SEEDED_CUSTOM_FIELD]

    transaction do
      offset = where(user:).maximum(:position).to_i
      SEEDS.each_with_index do |seed, index|
        title = I18n.t("admin_js.admin.new_navigation.registry.items.#{seed[:item]}.name")
        where(user:, url: seed[:url]).first_or_create!(
          title:,
          icon: seed[:icon],
          position: offset + index + 1,
        )
      end
      user.custom_fields[SEEDED_CUSTOM_FIELD] = true
      user.save_custom_fields
    end
  end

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
