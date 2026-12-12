# frozen_string_literal: true

class VideoAsset < ActiveRecord::Base
  TOKEN_BYTE_LENGTH = 16

  enum :state,
       { pending_upload: 0, queued: 1, probing: 2, processing: 3, ready: 4, failed: 5, deleted: 6 },
       prefix: true

  belongs_to :upload
  belongs_to :video_provider
  belongs_to :poster_upload, class_name: "Upload", optional: true
  has_many :video_tracks, dependent: :destroy
  has_many :video_usage_events, dependent: :nullify

  validates :token, presence: true, uniqueness: true, length: { maximum: 32 }
  validates :upload_id, presence: true, uniqueness: true
  validates :video_provider_id, presence: true
  validates :progress_percent, numericality: { in: 0..100 }

  before_validation :ensure_token, on: :create
  before_validation :ensure_renditions_array
  after_destroy :release_poster, :enqueue_storage_cleanup

  scope :active, -> { where.not(state: states[:deleted]) }
  scope :in_progress, -> { where(state: [states[:queued], states[:probing], states[:processing]]) }
  scope :sent_directly_by, ->(user) { joins(:upload).where(uploads: { user_id: user.id, url: "" }) }
  scope :eligible_for_retention,
        -> do
          where(state: states[:ready], source_pruned_at: nil)
            .where.not(completed_at: nil)
            .where.not(manifest_path: [nil, ""])
        end

  def secure?
    SiteSetting.secure_uploads? && upload&.secure?
  end

  # Whether the URLs a video plays from have to be asked for, as they are signed and expire.
  def signed_playback?
    secure? ||
      (video_provider.storage_mode_provider_managed? && adapter_instance.signs_all_playback?)
  end

  # A video its provider ingested has no file here, and a pruned one no longer has it.
  def original_playable?
    upload&.url.present? && source_pruned_at.nil?
  end

  def aspect_ratio
    return nil if width.blank? || height.blank? || height <= 0
    (width.to_f / height.to_f).round(4)
  end

  def adapter_instance
    video_provider.adapter_instance
  end

  def message_bus_channel
    "/video-assets/#{token}"
  end

  def storage_object_path(relative_path)
    return nil if storage_prefix.blank? || relative_path.blank?
    File.join(storage_prefix, relative_path)
  end

  def public_url_for_relative_path(relative_path)
    return nil if relative_path.blank?
    return relative_path if relative_path.start_with?("http://", "https://", "//")

    full_path = storage_object_path(relative_path)
    return nil if full_path.blank?

    if Discourse.store.external?
      # A site given a folder of its bucket keeps every file under it.
      key = File.join(*[Discourse.store.s3_bucket_folder_path, full_path].compact)
      Discourse.store.cdn_url(File.join(Discourse.store.absolute_base_url, key))
    else
      path_with_slash = full_path.start_with?("/") ? full_path : "/#{full_path}"
      UrlHelper.local_cdn_url("#{Discourse.base_path}#{path_with_slash}")
    end
  end

  def public_manifest_url
    return nil if signed_playback? || !state_ready?
    if video_provider.storage_mode_provider_managed?
      adapter_instance.public_manifest_url(self)
    else
      public_url_for_relative_path(manifest_path)
    end
  end

  def public_poster_url
    return nil if poster_upload.blank?
    return nil if secure?
    if Discourse.store.external?
      UrlHelper.cook_url(poster_upload.url, secure: false)
    else
      UrlHelper.local_cdn_url(poster_upload.url)
    end
  end

  def public_storyboard_url
    return nil if signed_playback? || !state_ready?
    if video_provider.storage_mode_provider_managed?
      adapter_instance.public_storyboard_url(self)
    else
      public_url_for_relative_path(storyboard_vtt_path)
    end
  end

  def public_fallback_mp4_url
    return nil if signed_playback? || !state_ready?
    if video_provider.storage_mode_provider_managed?
      adapter_instance.public_fallback_mp4_url(self)
    else
      public_url_for_relative_path(fallback_mp4_path)
    end
  end

  # The web server sends these to anyone who has their address, so the addresses are kept
  # from visitors of a site that does not let them download files.
  def files_withheld_from_visitors?
    SiteSetting.prevent_anons_from_downloading_files && !Discourse.store.external? &&
      video_provider.storage_mode_discourse_store?
  end

  def publish_status_update!
    payload = {
      token: token,
      upload_id: upload_id,
      state: state,
      progress_percent: progress_percent,
      width: width,
      height: height,
      duration_ms: duration_ms,
      blurhash: blurhash,
      secure: signed_playback?,
      error_code: error_code,
    }

    if state_ready? && !signed_playback?
      payload[:manifest_url] = public_manifest_url
      payload[:poster_url] = public_poster_url
      payload[:storyboard_url] = public_storyboard_url
      payload[:fallback_mp4_url] = public_fallback_mp4_url
      payload[:renditions] = renditions
    end

    targets = message_bus_targets
    targets.each { |opts| MessageBus.publish(message_bus_channel, payload, opts) }
  end

  def link_poster_to_references!
    return if poster_upload_id.blank? || upload.blank?

    # Readers of a secure upload are checked against the post it is kept for.
    if upload.access_control_post_id.present?
      Upload.where(id: poster_upload_id, access_control_post_id: nil).update_all(
        access_control_post_id: upload.access_control_post_id,
      )
    end

    now = Time.zone.now
    UploadReference.insert_all(
      [
        {
          upload_id: poster_upload_id,
          target_type: "Upload",
          target_id: upload.id,
          created_at: now,
          updated_at: now,
        },
      ],
    )

    Post
      .where(
        id: UploadReference.where(upload_id: upload_id, target_type: "Post").select(:target_id),
      )
      .includes(:topic)
      .find_each do |post|
        UploadReference.insert_all(
          [
            {
              upload_id: poster_upload_id,
              target_type: "Post",
              target_id: post.id,
              created_at: now,
              updated_at: now,
            },
          ],
        )
        if post.is_first_post? && post.topic.present? && post.topic.image_upload_id.blank?
          post.topic.update_column(:image_upload_id, poster_upload_id)
          extra_sizes =
            ThemeModifierHelper.new(
              theme_ids: Theme.user_selectable.pluck(:id),
            ).topic_thumbnail_sizes
          post.topic.generate_thumbnails!(extra_sizes: extra_sizes)
        end
      end
  end

  # A webhook and the job that asks after a video can find it finished at the same moment.
  # Only the first of them is told so here, and goes on to record the encode.
  def claim_completion!
    now = Time.zone.now
    return false if VideoAsset.where(id: id, completed_at: nil).update_all(completed_at: now) == 0

    self.completed_at = now
    clear_attribute_changes(%w[completed_at])
    true
  end

  def record_encode_usage!
    seconds = [(duration_ms.to_i / 1000.0).ceil, 1].max
    VideoUsageEvent.create!(
      video_provider_id: video_provider_id,
      video_asset_id: id,
      user_id: upload&.user_id,
      event_type: :encode,
      duration_seconds: seconds,
      output_bytes: total_output_bytes.to_i,
      created_at: Time.zone.now,
    )

    video_provider.video_credit_allocation&.record_usage!(seconds)
  end

  # The poster and the uploaded tracks are uploads of their own that no post refers to, so
  # they only follow the video's upload from here.
  def sync_security!(mark_secure)
    [poster_upload, *video_tracks.includes(:upload).map(&:upload)].compact.each do |dependent|
      next if dependent.secure? == mark_secure
      dependent.update_secure_status(source: "sync_with_video_asset", override: mark_secure)
    end

    Jobs.enqueue(:sync_video_asset_security, video_asset_id: id)
  end

  private

  def ensure_token
    self.token ||= SecureRandom.urlsafe_base64(TOKEN_BYTE_LENGTH)
  end

  def ensure_renditions_array
    self.renditions = [] if renditions.nil?
  end

  # The poster is kept by its tie to the video's upload, which nothing else removes.
  def release_poster
    return if poster_upload_id.blank?

    UploadReference.where(
      upload_id: poster_upload_id,
      target_type: "Upload",
      target_id: upload_id,
    ).delete_all
  end

  def enqueue_storage_cleanup
    return if storage_prefix.blank? && external_asset_id.blank? && external_upload_id.blank?

    Jobs.enqueue(
      :delete_video_asset_storage,
      video_provider_id: video_provider_id,
      storage_prefix: storage_prefix,
      external_asset_id: external_asset_id,
      external_upload_id: external_upload_id,
      poster_upload_id: poster_upload_id,
    )
  end

  def message_bus_targets
    if !secure?
      return [{ group_ids: [Group::AUTO_GROUPS[:trust_level_0]] }] if files_withheld_from_visitors?
      return [{}]
    end

    if upload&.access_control_post.present?
      post = upload.access_control_post
      topic = post.topic
      if topic&.private_message?
        targets = []
        user_ids = topic.topic_allowed_users.pluck(:user_id).uniq
        group_ids = topic.topic_allowed_groups.pluck(:group_id).uniq
        targets << { user_ids: user_ids } if user_ids.present?
        targets << { group_ids: group_ids } if group_ids.present?
        return targets
      elsif topic&.category&.read_restricted?
        group_ids = (topic.category.secure_group_ids + [Group::AUTO_GROUPS[:admins]]).uniq
        return group_ids.present? ? [{ group_ids: group_ids }] : []
      end
    end

    upload&.user_id.present? ? [{ user_ids: [upload.user_id] }] : []
  end
end

# == Schema Information
#
# Table name: video_assets
#
#  id                   :bigint           not null, primary key
#  attempts             :integer          default(0), not null
#  blurhash             :string(64)
#  completed_at         :datetime
#  dash_manifest_path   :string
#  duration_ms          :integer
#  error_code           :string(100)
#  error_message        :text
#  fallback_mp4_path    :string
#  frame_rate           :float
#  has_audio            :boolean          default(TRUE), not null
#  hdr_format           :string(32)
#  height               :integer
#  manifest_path        :string
#  progress_percent     :integer          default(0), not null
#  renditions           :jsonb            not null
#  source_archived_at   :datetime
#  source_backed_up_at  :datetime
#  source_codec         :string(64)
#  source_pruned_at     :datetime
#  started_at           :datetime
#  state                :integer          default("pending_upload"), not null
#  storage_prefix       :string
#  storyboard_vtt_path  :string
#  token                :string(32)       not null
#  total_output_bytes   :bigint
#  width                :integer
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  external_asset_id    :string
#  external_job_id      :string
#  external_playback_id :string
#  external_upload_id   :string
#  poster_upload_id     :bigint
#  upload_id            :bigint           not null
#  video_provider_id    :bigint           not null
#
# Indexes
#
#  idx_video_assets_state_completed_at       (state,completed_at)
#  index_video_assets_on_external_asset_id   (external_asset_id)
#  index_video_assets_on_external_job_id     (external_job_id)
#  index_video_assets_on_external_upload_id  (external_upload_id)
#  index_video_assets_on_poster_upload_id    (poster_upload_id)
#  index_video_assets_on_token               (token) UNIQUE
#  index_video_assets_on_upload_id           (upload_id) UNIQUE
#  index_video_assets_on_video_provider_id   (video_provider_id)
#
