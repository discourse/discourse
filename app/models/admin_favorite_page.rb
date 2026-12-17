# frozen_string_literal: true

# Spike: admin pages an admin starred, for the new admin navigation's Favorites.
class AdminFavoritePage < ActiveRecord::Base
  include AdminPage

  MAX_PER_USER = 50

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
