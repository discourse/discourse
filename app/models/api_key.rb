# frozen_string_literal: true

class ApiKey < ActiveRecord::Base
  class KeyAccessError < StandardError
  end

  has_many :api_key_scopes
  belongs_to :user
  belongs_to :created_by, class_name: "User"

  scope :active, -> { where("revoked_at IS NULL") }
  scope :revoked, -> { where.not(revoked_at: nil) }
  scope :with_key, ->(key) { where(key_hash: ApiKey.hash_key(key)) }

  validates :description, length: { maximum: 255 }
  validate :valid_scope_mode_scopes
  validate :all_users_scopes_restricted, on: :create
  validate :allowed_ips_are_valid

  enum :scope_mode, %i[global read_only granular].freeze

  after_initialize :generate_key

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

  DefaultAllowedIps = Data.define(:raw, :ips, :configured)
  INVALID_DEFAULT_WARNING_INTERVAL = 5.minutes
  MAX_ALLOWED_IPS = IpListSettingValidator::DEFAULT_MAX_ENTRIES
  PARSED_DEFAULT_ALLOWED_IPS = Concurrent::Map.new

  # Unparseable entries are dropped; a configured-but-unparseable default is
  # treated as deny-all by #ip_allowed? (fail closed) and logged.
  def self.default_allowed_ips
    parsed_default_allowed_ips.ips
  end

  # True when a non-blank default yields no usable entries, so every key
  # inheriting it is denied. Only a blank setting leaves keys unrestricted.
  def self.default_allowed_ips_invalid?
    parsed = parsed_default_allowed_ips
    parsed.configured && parsed.ips.empty?
  end

  # Memoized per site and invalidated when the raw value changes, so the
  # setting is not re-parsed on every API request.
  def self.parsed_default_allowed_ips
    raw = SiteSetting.api_key_default_allowed_ips
    db = RailsMultisite::ConnectionManagement.current_db
    cached = PARSED_DEFAULT_ALLOWED_IPS[db]
    return cached if cached&.raw == raw

    entries = raw.split(IpListSettingValidator::SEPARATOR).map(&:strip).reject(&:empty?)
    ips =
      entries.filter_map do |entry|
        IPAddr.new(entry) if !entry.include?("%")
      rescue IPAddr::Error
        nil
      end
    PARSED_DEFAULT_ALLOWED_IPS[db] = DefaultAllowedIps.new(
      raw: raw.dup.freeze,
      ips: ips.freeze,
      configured: raw.strip.present?,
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
      "ApiKey: api_key_default_allowed_ips is configured but contains no valid entries; denying key requests (site: #{db}).",
    )
  rescue Redis::BaseError
    # Logging is best-effort; the caller still denies the request.
  end

  # IPAddr#to_s drops the mask and Discourse's to_cidr_s patch assumes IPv4,
  # so format explicitly: bare address for full-host prefixes, "addr/prefix"
  # for ranges (including IPv6 /32, whose mask length alone looks "host-only").
  def self.format_ip(ip)
    host_only = ip.prefix >= (ip.ipv4? ? 32 : 128)
    host_only ? ip.to_s : "#{ip}/#{ip.prefix}"
  end

  # True when any stored entry failed the inet cast (pre-validation writes);
  # such keys deny every request.
  def allowed_ips_invalid?
    allowed_ips.present? && allowed_ips.any? { |ip| !ip.is_a?(IPAddr) }
  end

  def request_allowed?(env)
    return false if !ip_allowed?(env)

    if RouteMatcher.new(methods: :get, actions: %w[session#scopes about#index]).match?(env: env)
      return true
    end

    api_key_scopes.blank? || api_key_scopes.any? { |s| s.permits?(env) }
  end

  def update_last_used!(now = Time.zone.now)
    return if last_used_at && (last_used_at > 1.minute.ago)

    # using update_column to avoid the AR transaction
    update_column(:last_used_at, now)
  end

  private

  # A key's own allowed_ips replace the site-wide default rather than
  # narrowing it; the default only applies to keys without their own list.
  def ip_allowed?(env)
    ips = effective_allowed_ips
    return true if ips.nil?
    return false if ips.empty?

    client = client_ip(env)
    return false if client.nil?

    ips.any? { |allowed| allowed.native.include?(client) }
  end

  # nil means unrestricted; an empty list denies every request. Fails closed
  # when the key's list holds an uncastable entry or a non-blank default has
  # no parseable entries.
  def effective_allowed_ips
    if allowed_ips.present?
      return [] if allowed_ips_invalid?
      return allowed_ips
    end

    parsed = self.class.parsed_default_allowed_ips
    return nil if !parsed.configured

    self.class.warn_invalid_default if parsed.ips.empty?
    parsed.ips
  end

  # Deliberately not ActionDispatch's remote_ip, which takes X-Forwarded-For
  # from any peer. Rack only reads forwarding headers when the peer matches
  # Rack::Request.ip_filter (loopback, RFC 1918, fd00::/8, unix sockets).
  def client_ip(env)
    IPAddr.new(Rack::Request.new(env).ip.to_s).native
  rescue IPAddr::Error, ArgumentError
    nil
  end

  # Guards new writes only; legacy rows with uncastable entries must stay
  # updatable (notably revocable) until an admin repairs the list. Zone ids
  # cast to IPAddr in Ruby but cannot be stored in a Postgres inet column.
  def allowed_ips_are_valid
    return if !attribute_changed?("allowed_ips")
    return if allowed_ips.nil?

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
end

# == Schema Information
#
# Table name: api_keys
#
#  id            :integer          not null, primary key
#  allowed_ips   :inet             is an Array
#  description   :text
#  hidden        :boolean          default(FALSE), not null
#  key_hash      :string           not null
#  last_used_at  :datetime
#  revoked_at    :datetime
#  scope_mode    :integer
#  truncated_key :string           not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  created_by_id :integer
#  user_id       :integer
#
# Indexes
#
#  index_api_keys_on_key_hash  (key_hash)
#  index_api_keys_on_user_id   (user_id)
#
