# frozen_string_literal: true

class BotAdminConfirmation
  MAX_AGE = 3.hours
  GENERATION_NAMESPACE = "bot_admin_confirmation_generations"
  private_constant :GENERATION_NAMESPACE

  class Expired < StandardError
  end

  attr_reader :intent, :bot, :actor, :token, :expires_at

  def self.publish!(bot:, guardian:, attributes:, method:)
    token = SecureRandom.hex
    intent, primary_email =
      bot.with_lock do
        intent = BotRoleGrant::Intent.prepare_locked(bot:, role: "admin", guardian:, attributes:)
        ttl =
          (
            if method == "email"
              MAX_AGE
            else
              SecondFactor::AuthManager::MAX_CHALLENGE_AGE +
                SecondFactor::AuthManager::COMPLETION_GRACE_PERIOD
            end
          )
        expires_at = ttl.from_now
        if method == "email" && intent[:expires_at]
          expires_at = [expires_at, Time.iso8601(intent[:expires_at])].min
        end
        payload = {
          intent:,
          method:,
          actor_id: guardian.user.id,
          generation: generation_for(bot.id),
          expires_at: expires_at.utc.iso8601(6),
        }
        if method == "email"
          primary_email = UserEmail.lock.find_by!(user_id: guardian.user.id, primary: true)
          payload[:email_credential] = email_credential(primary_email)
        end
        Discourse.redis.multi do |redis|
          redis.setex(token_key(token), ttl.to_i, payload.to_json)
          redis.setex(latest_key(bot.id), ttl.to_i, token)
        end
        [intent, primary_email]
      end
    if primary_email
      Jobs.enqueue(
        :bot_admin_confirmation_email,
        to_address: primary_email.email,
        username: bot.username,
        token:,
        timeframe: intent[:timeframe],
        expires_at: intent[:expires_at],
      )
    end
    [intent, token]
  end

  def self.find!(token)
    data = read_payload(token)
    raise Expired if data&.dig(:method) != "email"

    confirmation = new(data)
    raise Expired if !confirmation.bot || !confirmation.actor
    unless current_payload?(confirmation.bot.id, data) &&
             Discourse.redis.get(latest_key(confirmation.bot.id)) == token
      raise Expired
    end

    confirmation
  end

  def self.pending(bot)
    data = latest_payload(bot.id)
    return if !data

    confirmation = new(data, bot:)
    return if !confirmation.actor

    confirmation.ensure_intent_current!
    confirmation.role_deadline
    confirmation
  rescue Expired, Discourse::InvalidAccess, BotRoleGrant::InvalidDeadline
    nil
  end

  def self.pending_for(bot)
    pending(bot)&.email_summary
  end

  def self.ensure_latest!(bot_id, token, method:)
    data = latest_payload(bot_id, lock_email: true)
    raise Expired unless data && data.fetch(:token) == token && data.fetch(:method) == method
  end

  # The caller holds the bot row lock. Redis entries are left to expire so invalidation
  # can commit without Redis and cannot delete a newer request.
  def self.invalidate!(bot_id, destination: nil)
    if destination
      intent = latest_payload(bot_id)&.fetch(:intent)
      return if !intent || [intent[:return_to], intent[:return_id]] != destination
    end

    # User custom fields can be replaced by unrelated profile saves.
    PluginStoreRow.upsert(
      {
        plugin_name: GENERATION_NAMESPACE,
        key: bot_id.to_s,
        type_name: "String",
        value: SecureRandom.hex,
      },
      unique_by: %i[plugin_name key],
    )
  end

  def self.generation_for(bot_id)
    PluginStoreRow.uncached do
      PluginStoreRow.where(plugin_name: GENERATION_NAMESPACE, key: bot_id.to_s).pick(:value)
    end
  end
  private_class_method :generation_for

  def self.current_payload?(bot_id, data)
    data.key?(:generation) && data.dig(:intent, :bot_id) == bot_id &&
      data[:generation] == generation_for(bot_id)
  end
  private_class_method :current_payload?

  def self.latest_payload(bot_id, lock_email: false)
    token = Discourse.redis.get(latest_key(bot_id))
    data = read_payload(token, lock_email:) if token
    data if data && current_payload?(bot_id, data)
  end
  private_class_method :latest_payload

  def self.email_credential(primary_email)
    Digest::SHA256.hexdigest("#{primary_email.cache_key_with_version}:#{primary_email.email}")
  end
  private_class_method :email_credential

  def self.read_payload(token, lock_email: false)
    payload = Discourse.redis.get(token_key(token))
    return if !payload
    data = JSON.parse(payload, symbolize_names: true)
    return if Time.iso8601(data.fetch(:expires_at)) <= Time.current
    if data[:method] == "email"
      primary_email =
        UserEmail.lock(lock_email).find_by(user_id: data.fetch(:actor_id), primary: true)
      return unless primary_email && data[:email_credential] == email_credential(primary_email)
    end
    data.merge(token:)
  end
  private_class_method :read_payload

  def self.token_key(token)
    "bot-admin-confirmation-token:#{token}"
  end
  private_class_method :token_key

  def self.latest_key(bot_id)
    "bot-admin-confirmation:#{bot_id}"
  end

  def initialize(data, bot: nil)
    @token = data.fetch(:token)
    @method = data.fetch(:method)
    @intent = data.fetch(:intent)
    @expires_at = Time.iso8601(data.fetch(:expires_at))
    @bot = bot || User.find_by(id: intent[:bot_id])
    @actor = User.find_by(id: data.fetch(:actor_id))
  end

  def email_summary
    return if @method != "email"

    {
      requested_by: actor.username,
      timeframe: intent[:timeframe],
      expires_at:,
      role_expires_at: intent[:expires_at],
    }
  end

  def two_factor?
    @method == "two_factor"
  end

  def at_destination?(name, resource_id)
    intent[:return_to] == name && intent[:return_id] == resource_id
  end

  def return_path
    BotRoleGrant::Intent.return_path(intent, bot, actor.guardian)
  end

  def timeframe_label
    BotRoleGrant.timeframe_label(intent[:timeframe], expires_at: intent[:expires_at])
  end

  def role_deadline
    BotRoleGrant.deadline(intent[:timeframe], intent[:expires_at])
  end

  def ensure_intent_current!
    guardian = actor.guardian
    guardian.ensure_can_manage_bot_roles!
    expected_grant_id = intent[:expected_grant_id]
    grants = bot.bot_role_grants.to_a
    current =
      if expected_grant_id
        grants.any? { |grant| grant.admin? && grant.id == expected_grant_id } &&
          guardian.can_change_bot_role?(bot, "admin", grants:)
      else
        guardian.can_grant_bot_role?(bot, "admin", grants:)
      end
    raise Expired if !current
  end

  def confirm!
    User::GrantBotRole.call(
      params: intent,
      guardian: actor.guardian,
      options: {
        confirmation: "email",
        confirmation_token: token,
      },
    ) do
      on_failed_contract { raise Expired }
      on_model_not_found(:bot) { |result| raise(result.exception || Expired) }
      on_model_not_found(:grant) { |result| raise(result.exception || Expired) }
      %i[can_administer_bot_roles actor_can_administer_bot_roles].each do |policy|
        on_failed_policy(policy) { raise Discourse::InvalidAccess }
      end
      %i[matches_expected_grant can_apply_grant confirmed_admin_grant].each do |policy|
        on_failed_policy(policy) { raise Expired }
      end
      on_exceptions { |error| raise error }
    end
  end
end
