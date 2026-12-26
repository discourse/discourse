# frozen_string_literal: true

class PostLocalization < ActiveRecord::Base
  include LocaleMatchable
  include HasPostUploadReferences

  belongs_to :post
  has_many :upload_references, as: :target, dependent: :destroy
  has_many :uploads, through: :upload_references

  validates :post_version, presence: true
  validates :locale, presence: true, length: { maximum: 20 }
  validates :raw, presence: true
  validates :cooked, presence: true
  validates :localizer_user_id, presence: true
  validates :locale, uniqueness: { scope: :post_id }
  validate :localizer_can_embed_media, if: :will_save_change_to_raw?

  after_commit :trigger_saved_event, on: %i[create update]

  private

  def localizer_can_embed_media
    return if post.nil?

    localizer = User.find_by(id: localizer_user_id)
    limit = localizer ? post.embedded_media_limit(localizer) : 0
    return if limit.nil?

    media = PostAnalyzer.new(raw, post.topic_id).embedded_media_keys
    return if media.size <= limit

    post_media = PostAnalyzer.new(post.raw, post.topic_id).embedded_media_keys.tally
    return if media.tally.all? { |key, count| count <= post_media.fetch(key, 0) }

    errors.add(:base, I18n.t(:localization_adds_media))
  end

  def trigger_saved_event
    DiscourseEvent.trigger(:post_localization_saved, self)
  end

  def access_control_post_id_for_upload
    post_id
  end
end

# == Schema Information
#
# Table name: post_localizations
#
#  id                :bigint           not null, primary key
#  cooked            :text             not null
#  locale            :string(20)       not null
#  post_version      :integer          not null
#  raw               :text             not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  localizer_user_id :integer          not null
#  post_id           :integer          not null
#
# Indexes
#
#  index_post_localizations_on_post_id             (post_id)
#  index_post_localizations_on_post_id_and_locale  (post_id,locale) UNIQUE
#
