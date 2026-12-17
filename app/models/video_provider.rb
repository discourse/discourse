# frozen_string_literal: true

class VideoProvider < ActiveRecord::Base
  SEEDED_ID_THRESHOLD = 0
  CLEANUP_JOB = "Jobs::DeleteVideoAssetStorage"
  CLEANUP_QUEUE = "low"

  # Keeps secrets out of logs and error reports that print the record.
  self.filter_attributes += %i[credentials]

  enum :storage_mode, { discourse_store: 0, provider_managed: 1 }, prefix: true
  enum :source_retention_policy,
       { keep_forever: 0, archive_after_days: 1, delete_after_days: 2 },
       prefix: :retention

  has_many :video_assets, dependent: :restrict_with_error
  has_many :video_usage_events, dependent: :delete_all
  has_one :video_credit_allocation, dependent: :destroy

  validates :name, presence: true, uniqueness: true, length: { maximum: 100 }
  validates :adapter, presence: true
  validate :validate_registered_adapter
  validate :validate_adapter_kept_with_videos, on: :update
  validate :validate_adapter_config
  validate :validate_default_must_be_enabled
  validate :validate_retention_days

  before_validation :sync_storage_mode_from_adapter
  before_validation :ensure_config_hash
  before_save :clear_other_defaults, if: -> { is_default? && will_save_change_to_is_default? }
  after_commit :clear_site_cache

  scope :enabled, -> { where(enabled: true) }
  scope :seeded, -> { where("id < ?", SEEDED_ID_THRESHOLD) }
  scope :custom, -> { where("id > ?", SEEDED_ID_THRESHOLD) }

  def self.default_provider
    enabled.find_by(is_default: true)
  end

  def self.active_for_ingest
    return nil if !SiteSetting.video_platform_enabled? || SiteSetting.secure_uploads?
    default_provider
  end

  def seeded?
    id.present? && id < SEEDED_ID_THRESHOLD
  end

  def credentials
    if seeded?
      env_raw = ENV["DISCOURSE_VIDEO_SEEDED_PROVIDER_CREDENTIALS_#{id.abs}"]
      if env_raw.present?
        begin
          return JSON.parse(env_raw).with_indifferent_access
        rescue JSON::ParserError
          return {}.with_indifferent_access
        end
      end
    end

    (super || {}).with_indifferent_access
  end

  def credentials=(hash)
    super(hash.is_a?(Hash) ? hash.deep_stringify_keys.reject { |_, v| v.nil? || v == "" } : {})
  end

  def merge_credentials!(updates)
    return if updates.blank?
    merged = credentials.to_h.deep_stringify_keys
    updates.deep_stringify_keys.each do |k, v|
      if v.nil?
        merged.delete(k)
      elsif v != ""
        merged[k] = v
      end
    end
    self.credentials = merged
  end

  def configured_credential_keys
    credentials.keys.map(&:to_s)
  end

  def adapter_class
    VideoPlatform::AdapterRegistry.fetch(adapter)
  end

  def adapter_instance
    adapter_class.new(self)
  end

  def missing_required_settings
    config_keys = required_keys(adapter_class.config_schema).select { |key| config[key].blank? }
    credential_keys =
      required_keys(adapter_class.credential_fields).select { |key| credentials[key].blank? }
    config_keys + credential_keys
  end

  def set_as_default!
    transaction do
      self.class.where(is_default: true).where.not(id: id).update_all(is_default: false)
      update!(is_default: true, enabled: true)
    end
  end

  def within_credit_quota?
    allocation = video_credit_allocation
    return true if allocation.nil?
    allocation.within_quota?
  end

  # Videos deleted or migrated away are removed from this provider by a job that needs its
  # adapter and credentials. The job can be scheduled, queued, running, or waiting to be
  # tried again after it failed.
  def cleanup_pending?
    return false if !persisted?

    site = RailsMultisite::ConnectionManagement.current_db
    removes_from_this_provider = ->(job) do
      next false if job.klass != CLEANUP_JOB

      args = job.args.first
      args["video_provider_id"] == id && args["current_site_id"] == site
    end

    waiting = [Sidekiq::ScheduledSet.new, Sidekiq::RetrySet.new, Sidekiq::Queue.new(CLEANUP_QUEUE)]
    waiting.any? { |jobs| jobs.any?(&removes_from_this_provider) } ||
      Sidekiq::Workers.new.any? { |_process, _thread, work| removes_from_this_provider.(work.job) }
  end

  def retention_applicable?
    retention_archive_after_days? || retention_delete_after_days?
  end

  private

  def required_keys(fields)
    fields.select { |field| field[:required] }.map { |field| field[:key] }
  end

  def sync_storage_mode_from_adapter
    return if adapter.blank? || !VideoPlatform::AdapterRegistry.valid_adapter?(adapter)
    self.storage_mode = adapter_class.storage_mode
  end

  def ensure_config_hash
    self.config = {} if config.nil?
  end

  def validate_registered_adapter
    return if adapter.blank?
    errors.add(:adapter, :inclusion) unless VideoPlatform::AdapterRegistry.valid_adapter?(adapter)
  end

  # Videos are found at their provider by what its adapter stored for them, which means
  # nothing to another adapter.
  def validate_adapter_kept_with_videos
    return if !adapter_changed?

    if video_assets.exists?
      errors.add(:adapter, I18n.t("video_platform.errors.adapter_has_videos"))
    elsif cleanup_pending?
      errors.add(:adapter, I18n.t("video_platform.errors.adapter_has_cleanup_pending"))
    end
  end

  def validate_adapter_config
    return if adapter.blank? || !VideoPlatform::AdapterRegistry.valid_adapter?(adapter)
    adapter_instance.validate_config(errors)
  end

  def validate_default_must_be_enabled
    errors.add(:is_default, :invalid) if is_default? && !enabled?
  end

  def validate_retention_days
    if retention_archive_after_days? || retention_delete_after_days?
      if source_retention_days.nil? || source_retention_days < 0
        errors.add(:source_retention_days, :greater_than_or_equal_to, count: 0)
      end
    end
  end

  def clear_other_defaults
    self.class.where(is_default: true).where.not(id: id).update_all(is_default: false)
  end

  def clear_site_cache
    Site.clear_anon_cache!
  end
end

# == Schema Information
#
# Table name: video_providers
#
#  id                      :bigint           not null, primary key
#  adapter                 :string(64)       not null
#  backup_to_store         :boolean          default(FALSE), not null
#  config                  :jsonb            not null
#  credentials             :jsonb            not null
#  enabled                 :boolean          default(TRUE), not null
#  is_default              :boolean          default(FALSE), not null
#  name                    :string(100)      not null
#  source_retention_days   :integer
#  source_retention_policy :integer          default("keep_forever"), not null
#  storage_mode            :integer          default("discourse_store"), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#
# Indexes
#
#  idx_video_providers_unique_default  (is_default) UNIQUE WHERE (is_default = true)
#  index_video_providers_on_adapter    (adapter)
#  index_video_providers_on_name       (name) UNIQUE
#
