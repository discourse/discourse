# frozen_string_literal: true

class CategoryLocalization < ActiveRecord::Base
  include LocaleMatchable

  belongs_to :category

  validates :locale, presence: true, length: { maximum: 20 }
  validates :name, presence: true, length: { maximum: 50 }
  validates :description, length: { maximum: 4000 }
  validates :category_id, uniqueness: { scope: :locale }

  after_commit do
    locale_changed = saved_change_to_locale? && locale_before_last_save.present?
    Site.clear_category_localization_cache(translated_locale: locale_changed ? nil : locale)
  end

  def description_first_paragraph
    return if description.blank?

    @@first_paragraph_cache ||= LruRedux::ThreadSafeCache.new(1000)
    @@first_paragraph_cache.getset(description) do
      Category.first_paragraph_description(cooked_description)
    end
  end

  def description_html(full: false)
    full ? cooked_description.presence : description_first_paragraph
  end

  def description_text(full: false)
    html = description_html(full:)
    return if html.blank?

    @@description_text_cache ||= LruRedux::ThreadSafeCache.new(1000)
    @@description_text_cache.getset(html) do
      ERB::Util.html_escape(Nokogiri::HTML5.fragment(html).text.strip).html_safe
    end
  end

  def description_excerpt(full: false)
    html = description_html(full:)
    return if html.blank?

    @@description_excerpt_cache ||= LruRedux::ThreadSafeCache.new(1000)
    @@description_excerpt_cache.getset(html) { PrettyText.excerpt(html, 300) }
  end

  private

  def cooked_description
    return if description.blank?

    @@cooked_description_cache ||= LruRedux::ThreadSafeCache.new(1000)
    @@cooked_description_cache.getset(description) { PrettyText.cook(description) }
  end
end

# == Schema Information
#
# Table name: category_localizations
#
#  id          :bigint           not null, primary key
#  description :string(4000)
#  locale      :string(20)       not null
#  name        :string(50)       not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  category_id :bigint           not null
#
# Indexes
#
#  index_category_localizations_on_category_id             (category_id)
#  index_category_localizations_on_category_id_and_locale  (category_id,locale) UNIQUE
#
