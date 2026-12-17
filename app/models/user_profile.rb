# frozen_string_literal: true

class UserProfile < ActiveRecord::Base
  BAKED_VERSION = 1

  belongs_to :user, inverse_of: :user_profile
  belongs_to :card_background_upload, class_name: "Upload"
  belongs_to :profile_background_upload, class_name: "Upload"
  belongs_to :granted_title_badge, class_name: "Badge"
  belongs_to :featured_topic, class_name: "Topic"

  has_many :upload_references, as: :target, dependent: :destroy
  has_many :user_profile_views, dependent: :destroy

  validates :bio_raw, length: { maximum: 3000 }, watched_words: true
  validates :website,
            url: true,
            length: {
              maximum: 3000,
            },
            allow_blank: true,
            if: :validate_website?
  validates :location, length: { maximum: 3000 }, watched_words: true
  validates :user, presence: true

  validate :website_domain_validator, if: :validate_website?

  before_save :cook
  before_save :apply_watched_words, if: :location?

  after_save :trigger_badges
  after_save :pull_hotlinked_image

  after_destroy { clear_flagged_profile_report!("reviewables.target_user_deleted") }

  after_save do
    if saved_change_to_profile_background_upload_id? ||
         saved_change_to_card_background_upload_id? || saved_change_to_bio_raw?
      sync_upload_references
    end
  end

  attr_accessor :skip_pull_hotlinked_image

  def clear_reported_content!
    # Moderation must succeed even if unrelated fields no longer pass profile validation.
    update_columns(
      bio_raw: nil,
      bio_cooked: nil,
      website: nil,
      location: nil,
      profile_background_upload_id: nil,
      card_background_upload_id: nil,
    )
    sync_upload_references
    trigger_badges
  end

  def clear_flagged_profile_report!(note_key)
    ReviewableFlaggedProfile.lock.find_by(target: self)&.clear_snapshot!(note_key)
  end

  def bio_excerpt(length = 350, opts = {})
    return nil if bio_cooked.blank?
    excerpt = PrettyText.excerpt(bio_cooked, length, opts).sub(/<br>\z/, "")
    return excerpt if excerpt.blank? || (user.has_trust_level?(TrustLevel[1]) && !user.suspended?)
    PrettyText.strip_links(excerpt)
  end

  def bio_processed
    if bio_cooked.blank? || (user.has_trust_level?(TrustLevel[1]) && !user.suspended?)
      return bio_cooked
    end
    PrettyText.strip_links(bio_cooked)
  end

  def bio_summary
    bio_excerpt(500, strip_links: true, text_entities: true)
  end

  def recook_bio
    bio_raw_will_change!
    cook
  end

  def upload_card_background(upload)
    update!(card_background_upload: upload)
  end

  def clear_card_background
    update!(card_background_upload: nil)
  end

  def upload_profile_background(upload)
    update!(profile_background_upload: upload)
  end

  def clear_profile_background
    update!(profile_background_upload: nil)
  end

  def self.rebake_old(limit)
    problems = []
    UserProfile
      .where("bio_cooked_version IS NULL OR bio_cooked_version < ?", BAKED_VERSION)
      .limit(limit)
      .each do |p|
        p.rebake!
      rescue => e
        problems << { profile: p, ex: e }
      end
    problems
  end

  def rebake!
    update_columns(bio_cooked: cooked, bio_cooked_version: BAKED_VERSION)
  end

  def self.import_url_for_user(background_url, user, options = nil)
    if SiteSetting.verbose_upload_logging
      Rails.logger.warn(
        "Verbose Upload Logging: Downloading profile background from #{background_url}",
      )
    end

    tempfile =
      FileHelper.download(
        background_url,
        max_file_size: SiteSetting.max_image_size_kb.kilobytes,
        tmp_file_name: "sso-profile-background",
        follow_redirect: true,
        skip_rate_limit: true,
      )

    return unless tempfile

    ext = FastImage.type(tempfile).to_s
    tempfile.rewind

    is_card_background = !options || options[:is_card_background]
    type = is_card_background ? "card_background" : "profile_background"

    upload =
      UploadCreator.new(
        tempfile,
        "external-profile-background." + ext,
        origin: background_url,
        type: type,
      ).create_for(user.id)

    if is_card_background
      user.user_profile.upload_card_background(upload)
    else
      user.user_profile.upload_profile_background(upload)
    end
  rescue Net::ReadTimeout, FinalDestination::HTTPError
    # skip saving, we are not connected to the net
  ensure
    tempfile.close! if tempfile && tempfile.respond_to?(:close!)
  end

  protected

  def trigger_badges
    BadgeGranter.queue_badge_grant(Badge::Trigger::UserChange, user: self)
  end

  def pull_hotlinked_image
    if !skip_pull_hotlinked_image && saved_change_to_bio_raw?
      Jobs.enqueue_in(
        SiteSetting.editing_grace_period,
        :pull_user_profile_hotlinked_images,
        user_id: user_id,
      )
    end
  end

  private

  def sync_upload_references
    upload_ids =
      [profile_background_upload_id, card_background_upload_id] + Upload.extract_upload_ids(bio_raw)
    UploadReference.ensure_exist!(upload_ids:, target: self)
  end

  def self.remove_featured_topic_from_all_profiles(topic)
    where(featured_topic_id: topic.id).update_all(featured_topic_id: nil)
  end

  def cooked
    if bio_raw.present?
      PrettyText.cook(
        bio_raw,
        omit_nofollow: user.has_trust_level?(TrustLevel[3]) && !SiteSetting.tl3_links_no_follow,
      )
    else
      nil
    end
  end

  def cook
    if bio_raw.present?
      if bio_raw_changed?
        self.bio_cooked = cooked
        self.bio_cooked_version = BAKED_VERSION
      end
    else
      self.bio_cooked = nil
    end
  end

  def apply_watched_words
    self.location = WordWatcher.apply_to_text(location)
  end

  def website_domain_validator
    allowed_domains = SiteSetting.allowed_user_website_domains
    return if allowed_domains.blank? || website.blank?

    domain =
      begin
        URI.parse(website).host
      rescue URI::Error
      end
    if allowed_domains.split("|").exclude?(domain)
      errors.add :base,
                 I18n.t(
                   "user.website.domain_not_allowed",
                   domains: allowed_domains.split("|").join(", "),
                 )
    end
  end

  def validate_website?
    new_record? || website_changed?
  end
end

# == Schema Information
#
# Table name: user_profiles
#
#  bio_cooked                   :text
#  bio_cooked_version           :integer
#  bio_raw                      :text
#  dismissed_banner_key         :integer
#  location                     :string(3000)
#  views                        :integer          default(0), not null
#  website                      :string(3000)
#  card_background_upload_id    :integer
#  featured_topic_id            :integer
#  granted_title_badge_id       :bigint
#  profile_background_upload_id :integer
#  user_id                      :integer          not null, primary key
#
# Indexes
#
#  index_user_profiles_on_bio_cooked_version            (bio_cooked_version)
#  index_user_profiles_on_card_background_upload_id     (card_background_upload_id)
#  index_user_profiles_on_granted_title_badge_id        (granted_title_badge_id)
#  index_user_profiles_on_profile_background_upload_id  (profile_background_upload_id)
#
# Foreign Keys
#
#  fk_rails_...  (card_background_upload_id => uploads.id)
#  fk_rails_...  (granted_title_badge_id => badges.id)
#  fk_rails_...  (profile_background_upload_id => uploads.id)
#
