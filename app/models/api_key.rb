# frozen_string_literal: true

class ApiKey < ActiveRecord::Base
  class KeyAccessError < StandardError
  end

  has_many :api_key_scopes
  belongs_to :user
  belongs_to :created_by, class_name: "User"

  scope :active,
        -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }
  scope :using_default_ips, -> { active.where(allowed_ips_include_default: true) }
  scope :revoked, -> { where.not(revoked_at: nil) }
  scope :with_key, ->(key) { where(key_hash: ApiKey.hash_key(key)) }

  validates :description, length: { maximum: 255 }
  validate :valid_scope_mode_scopes
  validate :all_users_scopes_restricted, on: :create
  validate :expires_in_future, on: :create
  validate :allowed_ips_are_valid

  enum :scope_mode, %i[global read_only granular].freeze

  after_initialize :generate_key
  after_commit :refresh_empty_default_problem_check

  def generate_key
    if !key_hash
      @key ||= SecureRandom.hex(32) # Not saved to DB
      self.truncated_key = key[0..3]
      self.key_hash = ApiKey.hash_key(key)
    end
  end

  def key
    unless key_available?
      raise KeyAccessError.new "API key is only accessible immediately after creation"
    end
    @key
  end

  def key_available?
    @key.present?
  end

  def self.with_authorized_target!(guardian, target_id)
    actor_id = guardian.user.id
    transaction do
      # Restore also follows this order: users by ID, then the API key row.
      users = User.where(id: [actor_id, target_id].compact).order(:id).lock.index_by(&:id)
      actor = users[actor_id]
      target = users[target_id]
      raise Discourse::NotFound if target_id && !target
      raise Discourse::InvalidAccess unless actor&.admin?
      yield target, actor
    end
  end

  def self.last_used_epoch
    SiteSetting.api_key_last_used_epoch.presence
  end

  def self.revoke_unused_keys!
    return if SiteSetting.revoke_api_keys_unused_days == 0 # Never expire keys
    to_revoke =
      active.where(
        "GREATEST(last_used_at, created_at, updated_at, :epoch) < :threshold",
        epoch: last_used_epoch,
        threshold: SiteSetting.revoke_api_keys_unused_days.days.ago,
      )

    to_revoke.find_each do |api_key|
      ApiKey.transaction do
        api_key.update!(revoked_at: Time.zone.now)

        StaffActionLogger.new(Discourse.system_user).log_api_key(
          api_key,
          UserHistory.actions[:api_key_update],
          changes: api_key.saved_changes,
          context:
            I18n.t(
              "staff_action_logs.api_key.automatic_revoked",
              count: SiteSetting.revoke_api_keys_unused_days,
            ),
        )
      end
    end
  end

  def self.revoke_max_life_keys!
    return if SiteSetting.revoke_api_keys_maxlife_days == 0

    revoke_days_ago = SiteSetting.revoke_api_keys_maxlife_days.days.ago
    to_revoke = ApiKey.active.where("created_at < ?", revoke_days_ago)

    to_revoke.find_each do |api_key|
      ApiKey.transaction do
        api_key.update!(revoked_at: Time.zone.now)

        StaffActionLogger.new(Discourse.system_user).log_api_key(
          api_key,
          UserHistory.actions[:api_key_update],
          changes: api_key.saved_changes,
          context:
            I18n.t(
              "staff_action_logs.api_key.automatic_revoked_max_life",
              count: SiteSetting.revoke_api_keys_maxlife_days,
            ),
        )
      end
    end
  end

  def self.hash_key(key)
    Digest::SHA256.hexdigest key
  end

  DefaultAllowedIps = Data.define(:raw, :ips, :invalid, :allows_any)
  DEFAULT_ALLOWED_IPS_TOKEN = "default"
  INVALID_DEFAULT_WARNING_INTERVAL = 5.minutes
  MAX_ALLOWED_IPS = IpListSettingValidator::DEFAULT_MAX_ENTRIES

  # Hidden keys are affected by setting changes but never appear in the index.
  def self.default_ip_key_counts
    counts = using_default_ips.group(:hidden).count
    { total: counts.values.sum, visible: counts.fetch(false, 0) }
  end

  # Unparseable entries are dropped. An empty default allows nothing.
  def self.default_allowed_ips
    parsed_default_allowed_ips.ips
  end

  def self.formatted_default_allowed_ips
    default_allowed_ips.map { |ip| format_ip(ip) }
  end

  def self.default_allowed_ips_invalid?
    parsed_default_allowed_ips.invalid
  end

  # IPAddr#== ignores the prefix, so compare prefixes explicitly.
  def self.ips_allow_any?(ips)
    ips.any? { |ip| ip.ipv4? && ip.prefix == 0 } && ips.any? { |ip| ip.ipv6? && ip.prefix == 0 }
  end

  def self.parsed_default_allowed_ips
    raw = SiteSetting.api_key_default_allowed_ips
    cache = SiteSetting.parsed_settings_cache
    cached = cache[:api_key_default_allowed_ips]
    return cached if cached&.raw == raw

    entries = IpListSettingValidator.entries(raw)
    ips = entries.filter_map { |entry| IpListSettingValidator.parse(entry) }.uniq
    cache[:api_key_default_allowed_ips] = DefaultAllowedIps.new(
      raw: raw.dup.freeze,
      ips: ips.freeze,
      invalid: entries.any? && ips.empty?,
      allows_any: ips_allow_any?(ips),
    )
  end

  def self.warn_invalid_default
    db = RailsMultisite::ConnectionManagement.current_db
    @invalid_default_warned_at ||= Concurrent::Map.new
    # Process-local guard keeps Redis off the per-request path between warnings.
    return if @invalid_default_warned_at[db]&.>(INVALID_DEFAULT_WARNING_INTERVAL.ago)
    @invalid_default_warned_at[db] = Time.zone.now

    # Redis keys are namespaced per site; this dedupes across processes.
    key = "api_key_invalid_default_allowed_ips_warned"
    return if !Discourse.redis.set(key, 1, nx: true, ex: INVALID_DEFAULT_WARNING_INTERVAL.to_i)

    Rails.logger.warn(
      "ApiKey: api_key_default_allowed_ips contains no valid entries, so it contributes no addresses to keys that include it (site: #{db}).",
    )
  rescue Redis::BaseError
    # Logging is best-effort; the caller still denies the request.
  end

  # IPAddr#to_s loses the prefix, and to_cidr_s treats IPv6 /32 as a host.
  def self.format_ip(ip)
    ip.prefix == (ip.ipv4? ? 32 : 128) ? ip.to_s : "#{ip}/#{ip.prefix}"
  end

  def self.format_acl(ips, include_default, invalid: nil)
    entries = Array(ips).filter_map { |ip| ip.is_a?(IPAddr) ? format_ip(ip) : invalid }
    entries << DEFAULT_ALLOWED_IPS_TOKEN if include_default
    entries
  end

  def allowed_ips=(value)
    super
    # A list assigned on its own has always meant only these addresses.
    if value.present? && !allowed_ips_include_default_came_from_user?
      self.allowed_ips_include_default = false
    end

    # Array#== uses IPAddr#==, which ignores CIDR prefixes. eql? includes them.
    unless allowed_ips_changed? || allowed_ips_in_database.eql?(allowed_ips)
      allowed_ips_will_change!
    end
  end

  def allowed_ips_invalid?
    allowed_ips.present? && allowed_ips.any? { |ip| !ip.is_a?(IPAddr) }
  end

  def allowed_ips_acl
    self.class.format_acl(allowed_ips, allowed_ips_include_default)
  end

  def ip_access
    ips = effective_allowed_ips
    return "any" if ips == :any || self.class.ips_allow_any?(ips)
    ips.empty? ? "blocked" : "restricted"
  end

  def request_allowed?(env)
    return false if !ip_allowed?(env)

    if RouteMatcher.new(methods: :get, actions: %w[session#scopes about#index]).match?(env: env)
      return true
    end

    api_key_scopes.blank? || api_key_scopes.any? { |s| s.permits?(env) }
  end

  alias_method :allow?, :request_allowed?

  def expired?
    expires_at.present? && expires_at <= Time.current
  end

  def update_last_used!(now = Time.zone.now)
    return if last_used_at && (last_used_at > 1.minute.ago)

    # using update_column to avoid the AR transaction
    update_column(:last_used_at, now)
  end

  private

  def effective_allowed_ips
    return [] if allowed_ips_invalid?
    return Array(allowed_ips) unless allowed_ips_include_default

    default = self.class.parsed_default_allowed_ips
    self.class.warn_invalid_default if default.invalid
    # Avoid resolving the client IP for the out-of-the-box default.
    return :any if default.allows_any
    allowed_ips.present? ? allowed_ips + default.ips : default.ips
  end

  def ip_allowed?(env)
    ips = effective_allowed_ips
    return true if ips == :any
    return false if ips.empty?

    client = client_ip(env)
    return false if client.nil?

    ips.any? { |allowed| allowed.native.include?(client) }
  end

  # Deliberately not ActionDispatch's remote_ip, which takes X-Forwarded-For
  # from any peer. Rack only reads forwarding headers when the peer matches
  # Rack::Request.ip_filter (loopback, RFC 1918, fd00::/8, unix sockets).
  def client_ip(env)
    request = Rack::Request.new(env)
    IPAddr.new(request.ip.to_s).native
  rescue IPAddr::Error, ArgumentError
    nil
  end

  # Legacy invalid keys must remain revocable until an admin repairs the list.
  def allowed_ips_are_valid
    return unless allowed_ips_changed? && allowed_ips

    if allowed_ips.size > MAX_ALLOWED_IPS
      errors.add(:allowed_ips, :too_many, count: MAX_ALLOWED_IPS)
    elsif allowed_ips.any? { |ip| !ip.is_a?(IPAddr) || (ip.ipv6? && ip.zone_id) }
      errors.add(:allowed_ips, :invalid)
    end
  end

  def valid_scope_mode_scopes
    if granular? && api_key_scopes.empty?
      errors.add(
        :api_key_scopes,
        I18n.t("activerecord.errors.models.api_key.base.at_least_one_granular_scope"),
      )
    elsif read_only? && !valid_read_only_scope?
      errors.add(:api_key_scopes, I18n.t("activerecord.errors.models.api_key.base.read_only_scope"))
    end
  end

  def expires_in_future
    return if !expired?

    errors.add(
      :expires_at,
      I18n.t("activerecord.errors.models.api_key.attributes.expires_at.in_the_past"),
    )
  end

  def all_users_scopes_restricted
    return if user.present?

    api_key_scopes.each do |scope|
      missing = scope.missing_required_params_for_all_users
      next if missing.empty?

      errors.add(
        :base,
        I18n.t(
          "activerecord.errors.models.api_key.base.all_users_scope_requires_parameters",
          scope_name: "#{scope.resource}:#{scope.action}",
          parameters: missing.join(", "),
        ),
      )
    end
  end

  def valid_read_only_scope?
    api_key_scopes.size == 1 && api_key_scopes.first.resource == "global" &&
      api_key_scopes.first.action == "read"
  end

  def refresh_empty_default_problem_check
    return if self.class.default_allowed_ips.present?
    unless saved_change_to_allowed_ips_include_default?
      return unless allowed_ips_include_default
      return unless destroyed? || saved_changes.keys.intersect?(%w[id revoked_at expires_at hidden])
    end

    ProblemCheck::ApiKeyDefaultAllowedIpsEmpty.new.run
  end
end

# == Schema Information
#
# Table name: api_keys
#
#  id                          :integer          not null, primary key
#  allowed_ips                 :inet             is an Array
#  allowed_ips_include_default :boolean          default(TRUE), not null
#  description                 :text
#  expires_at                  :datetime
#  hidden                      :boolean          default(FALSE), not null
#  key_hash                    :string           not null
#  last_used_at                :datetime
#  revoked_at                  :datetime
#  scope_mode                  :integer
#  truncated_key               :string           not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  created_by_id               :integer
#  user_id                     :integer
#
# Indexes
#
#  index_api_keys_on_key_hash  (key_hash)
#  index_api_keys_on_user_id   (user_id)
#
