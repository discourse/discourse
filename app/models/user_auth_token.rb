# frozen_string_literal: true
require "digest/sha1"

class UserAuthToken < ActiveRecord::Base
  belongs_to :user
  has_one :anonymous_mode_session
  has_many :push_subscriptions, dependent: :delete_all

  # Store a reference to the raw association reader, since we're
  # overriding `#user` later in the class definition.
  alias_method :acting_user, :user

  # A bind attribute rather than a SQL fragment, so the lookup can compile it with a placeholder.
  scope :unexpired,
        ->(cutoff = SiteSetting.maximum_session_age.hours.ago) do
          where(
            arel_table[:rotated_at].gt(
              predicate_builder.build_bind_attribute("rotated_at", cutoff),
            ),
          )
        end

  # A switch can retire the cookie while this request is running. Its login ID
  # must come from the same snapshot as authentication, not from cookie history.
  scope :with_login_id,
        -> do
          left_joins(:anonymous_mode_session).select(
            # A static projection, so marking it retryable keeps the lookup retryable.
            Arel.sql(
              "user_auth_tokens.*, COALESCE(anonymous_mode_sessions.id, user_auth_tokens.id) AS login_id",
              retryable: true,
            ),
          )
        end

  ROTATE_TIME_MINS = 10
  ROTATE_TIME = ROTATE_TIME_MINS.minutes
  # used when token did not arrive at client
  URGENT_ROTATE_TIME = 1.minute

  MAX_SESSION_COUNT = 60

  USER_ACTIONS = ["generate"]

  attr_accessor :unhashed_auth_token

  before_destroy do
    UserAuthToken.log_verbose(
      action: "destroy",
      user_auth_token_id: id,
      user_id: user_id,
      user_agent: user_agent,
      client_ip: client_ip,
      auth_token: auth_token,
    )
  end

  def user
    impersonated_user || acting_user
  end

  def impersonated_user
    return if impersonated_user_id.blank?
    return if impersonation_expires_at.blank? || impersonation_expires_at.past?

    actor = BotRoleGrant.enforce_for_request!(acting_user)
    puppet = User.eager_load(:user_option).find_by(id: impersonated_user_id)

    return if !actor&.guardian&.can_impersonate?(puppet)

    puppet.tap do |user|
      user.is_impersonating = true
      user.impersonation_expires_at = impersonation_expires_at
    end
  end

  def self.log(info)
    UserAuthTokenLog.create!(info)
  end

  def self.log_verbose(info)
    log(info) if SiteSetting.verbose_auth_token_logging
  end

  RAD_PER_DEG = Math::PI / 180
  EARTH_RADIUS_KM = 6371 # kilometers

  def self.login_location(ip)
    ipinfo = DiscourseIpInfo.get(ip)

    ipinfo[:latitude] && ipinfo[:longitude] ? [ipinfo[:latitude], ipinfo[:longitude]] : nil
  end

  def self.distance(loc1, loc2)
    lat1_rad, lon1_rad = loc1[0] * RAD_PER_DEG, loc1[1] * RAD_PER_DEG
    lat2_rad, lon2_rad = loc2[0] * RAD_PER_DEG, loc2[1] * RAD_PER_DEG

    a =
      Math.sin((lat2_rad - lat1_rad) / 2)**2 +
        Math.cos(lat1_rad) * Math.cos(lat2_rad) * Math.sin((lon2_rad - lon1_rad) / 2)**2
    c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a))

    c * EARTH_RADIUS_KM
  end

  def self.is_suspicious(user_id, user_ip)
    return false unless User.find_by(id: user_id)&.staff?

    ips = UserAuthTokenLog.where(user_id: user_id).pluck(:client_ip)
    ips.delete_at(ips.index(user_ip) || ips.length) # delete one occurrence (current)
    ips.uniq!
    return false if ips.empty? # first login is never suspicious

    if user_location = login_location(user_ip)
      ips.none? do |ip|
        if location = login_location(ip)
          distance(user_location, location) < SiteSetting.max_suspicious_distance_km
        end
      end
    end
  end

  def self.generate!(
    user_id:,
    user_agent: nil,
    client_ip: nil,
    path: nil,
    staff: nil,
    impersonate: false,
    authenticated_with_oauth: false
  )
    token = SecureRandom.hex(16)
    hashed_token = hash_token(token)
    user_auth_token =
      UserAuthToken.create!(
        user_id: user_id,
        user_agent: user_agent,
        client_ip: client_ip,
        auth_token: hashed_token,
        prev_auth_token: hashed_token,
        rotated_at: Time.zone.now,
        authenticated_with_oauth: !!authenticated_with_oauth,
      )
    user_auth_token.unhashed_auth_token = token

    log(
      action: "generate",
      user_auth_token_id: user_auth_token.id,
      user_id: user_id,
      user_agent: user_agent,
      client_ip: client_ip,
      path: path,
      auth_token: hashed_token,
    )

    if staff && !impersonate
      Jobs.enqueue(
        :suspicious_login,
        user_id: user_id,
        client_ip: client_ip,
        user_agent: user_agent,
      )
    end

    user_auth_token
  end

  def self.for_device_list(user, current_login_id: nil)
    find_by_sql([<<~SQL, { user_id: user.id, current_id: current_login_id }])
      SELECT tokens.*,
             CASE WHEN sessions.master_user_id = :user_id THEN sessions.id ELSE tokens.id END AS device_id,
             (COALESCE(sessions.id, tokens.id) = :current_id) IS TRUE AS current_device
      FROM user_auth_tokens tokens
      LEFT JOIN anonymous_mode_sessions sessions ON sessions.user_auth_token_id = tokens.id
      WHERE tokens.id IN (
        SELECT id FROM user_auth_tokens WHERE user_id = :user_id
        UNION ALL
        SELECT user_auth_token_id FROM anonymous_mode_sessions WHERE master_user_id = :user_id
      )
    SQL
  end

  def self.revoke_device!(user, device_id, current_login_id:)
    user.with_credential_lock do
      session = AnonymousModeSession.find_by(id: device_id, master_user_id: user.id)
      token = session&.user_auth_token || with_login_id.find_by(id: device_id, user_id: user.id)
      login_id = session&.id || token&.login_id
      raise Discourse::InvalidParameters.new(:token_id) if !token || login_id == current_login_id
      token.destroy!
    end
  end

  def revoke_login!(login_id)
    acting_user&.with_credential_lock do
      token_id = AnonymousModeSession.where(id: login_id).pick(:user_auth_token_id) || login_id
      UserAuthToken.find_by(id: token_id)&.destroy!
    end
  end

  def self.matching_token_hash(token_hash, cutoff = SiteSetting.maximum_session_age.hours.ago)
    where(auth_token: token_hash).or(where(prev_auth_token: token_hash)).unexpired(cutoff)
  end

  def self.lookup_relation(token_hash, cutoff)
    matching_token_hash(token_hash, cutoff).with_login_id.order(:id)
  end
  private_class_method :lookup_relation

  LOOKUP_LOADER =
    JoinLoader.compile(self, { user: :user_option }) do |params|
      lookup_relation(params.bind, params.bind)
    end
  private_constant :LOOKUP_LOADER

  # Verbose logging annotates each lookup with its path, which a compiled statement cannot carry.
  ANNOTATED_LOOKUP_LOADER = JoinLoader.new(self, { user: :user_option })
  private_constant :ANNOTATED_LOOKUP_LOADER

  def self.lookup(unhashed_token, opts = nil)
    mark_seen = opts && opts[:seen]

    token = hash_token(unhashed_token)
    cutoff = SiteSetting.maximum_session_age.hours.ago
    user_token =
      if SiteSetting.verbose_auth_token_logging && path = opts&.dig(:path)
        ANNOTATED_LOOKUP_LOADER.take(lookup_relation(token, cutoff).annotate("path:#{path}"))
      else
        LOOKUP_LOADER.take(token, cutoff)
      end

    if !user_token
      log_verbose(
        action: "miss token",
        user_id: nil,
        auth_token: token,
        user_agent: opts && opts[:user_agent],
        path: opts && opts[:path],
        client_ip: opts && opts[:client_ip],
      )

      return nil
    end

    if user_token.auth_token != token && user_token.prev_auth_token == token &&
         user_token.auth_token_seen
      changed_rows =
        UserAuthToken
          .where("rotated_at < ?", 1.minute.ago)
          .where(id: user_token.id, prev_auth_token: token)
          .update_all(auth_token_seen: false)

      # not updating AR model cause we want to give it one more req
      # with wrong cookie
      UserAuthToken.log_verbose(
        action: changed_rows == 0 ? "prev seen token unchanged" : "prev seen token",
        user_auth_token_id: user_token.id,
        user_id: user_token.user_id,
        auth_token: user_token.auth_token,
        user_agent: opts && opts[:user_agent],
        path: opts && opts[:path],
        client_ip: opts && opts[:client_ip],
      )
    end

    if mark_seen && user_token && !user_token.auth_token_seen && user_token.auth_token == token
      # we must protect against concurrency issues here
      changed_rows =
        UserAuthToken.where(id: user_token.id, auth_token: token).update_all(
          auth_token_seen: true,
          seen_at: Time.zone.now,
        )

      if changed_rows == 1
        # not doing a reload so we don't risk loading a rotated token
        user_token.auth_token_seen = true
        user_token.seen_at = Time.zone.now
      end

      log_verbose(
        action: changed_rows == 0 ? "seen wrong token" : "seen token",
        user_auth_token_id: user_token.id,
        user_id: user_token.user_id,
        auth_token: user_token.auth_token,
        user_agent: opts && opts[:user_agent],
        path: opts && opts[:path],
        client_ip: opts && opts[:client_ip],
      )
    end

    user_token
  end

  def self.hash_token(token)
    Digest::SHA1.base64digest("#{token}#{GlobalSetting.safe_secret_key_base}")
  end

  def self.cleanup!
    cutoff = SiteSetting.maximum_session_age.hours.ago
    UserAuthTokenLog.where(
      "created_at < :time AND action NOT IN (:preserved_actions)",
      time: cutoff - ROTATE_TIME,
      preserved_actions: %w[suspicious generate],
    ).delete_all

    RetiredUserAuthToken.where("rotated_at < ?", cutoff).delete_all
    where("rotated_at < ?", cutoff - ROTATE_TIME).delete_all
  end

  def rotate!(info = nil)
    user_agent = info && info[:user_agent] || self.user_agent
    client_ip = info && info[:client_ip] || self.client_ip

    token = SecureRandom.hex(16)

    result =
      DB.exec(
        "
  UPDATE user_auth_tokens
  SET
    auth_token_seen = false,
    seen_at = null,
    user_agent = :user_agent,
    client_ip = :client_ip,
    prev_auth_token = case when auth_token_seen then auth_token else prev_auth_token end,
    auth_token = :new_token,
    rotated_at = :now
  WHERE id = :id AND (auth_token_seen or rotated_at < :safeguard_time)
",
        id: id,
        user_agent: user_agent,
        client_ip: client_ip&.to_s,
        now: Time.zone.now,
        new_token: UserAuthToken.hash_token(token),
        safeguard_time: 30.seconds.ago,
      )

    if result > 0
      reload
      self.unhashed_auth_token = token

      UserAuthToken.log(
        action: "rotate",
        user_auth_token_id: id,
        user_id: user_id,
        auth_token: auth_token,
        user_agent: user_agent,
        client_ip: client_ip,
        path: info && info[:path],
      )

      true
    else
      false
    end
  end

  def self.enforce_session_count_limit!(user_id)
    tokens_to_destroy =
      where(user_id: user_id)
        .where("rotated_at > ?", SiteSetting.maximum_session_age.hours.ago)
        .order("rotated_at DESC")
        .offset(MAX_SESSION_COUNT)

    tokens_to_destroy.delete_all # Returns the number of deleted rows
  end
end

# == Schema Information
#
# Table name: user_auth_tokens
#
#  id                       :integer          not null, primary key
#  auth_token               :string           not null
#  auth_token_seen          :boolean          default(FALSE), not null
#  authenticated_with_oauth :boolean          default(FALSE)
#  client_ip                :inet
#  impersonation_expires_at :datetime
#  prev_auth_token          :string           not null
#  rotated_at               :datetime         not null
#  seen_at                  :datetime
#  user_agent               :string
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  impersonated_user_id     :integer
#  user_id                  :integer          not null
#
# Indexes
#
#  index_user_auth_tokens_on_auth_token                (auth_token) UNIQUE
#  index_user_auth_tokens_on_impersonation_expires_at  (impersonation_expires_at) WHERE (impersonation_expires_at IS NOT NULL)
#  index_user_auth_tokens_on_prev_auth_token           (prev_auth_token) UNIQUE
#  index_user_auth_tokens_on_user_id                   (user_id)
#
