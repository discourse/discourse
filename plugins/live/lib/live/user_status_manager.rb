# frozen_string_literal: true

module Live
  class UserStatusManager
    EMOJI = "studio_microphone"
    AFK_EMOJI = "zzz"
    # Users whose current status was written by us. Emoji alone can't identify
    # ownership — anyone can pick zzz from the status picker — and the sweep
    # must never touch a status it didn't set. Self-healing: heartbeats
    # re-add, and Redis drops the key once the set empties.
    # Keep the persisted key so statuses without an expiry remain eligible for cleanup.
    OWNERS_KEY = "voice:status_owners"
    # A status younger than this is skipped by the sweep: it may have been set
    # by a join that raced the sweep's liveness snapshot, and the heartbeat
    # only refreshes statuses that still exist, so a wrong clear would stick.
    STALE_GRACE_PERIOD = 30.seconds

    # Statuses carry no ends_at: they mirror room presence, not a timer, so
    # the tooltip shows no "until" line. Leave/kick clear them directly;
    # crashed or lapsed clients are reaped by clear_stale_statuses.
    def self.set_live_status(user, room)
      return if user.bot?

      return unless SiteSetting.enable_user_status
      return unless SiteSetting.live_auto_status_enabled
      return if user_has_non_live_status?(user)

      set_status(user, status_description(room), EMOJI)
    end

    def self.set_afk_status(user, room)
      return if user.bot?

      return unless SiteSetting.enable_user_status
      return unless live_status_active?(user)

      set_status(user, status_description(room, afk: true), AFK_EMOJI)
    end

    def self.clear_live_status(user)
      return unless SiteSetting.enable_user_status

      Discourse.redis.srem(OWNERS_KEY, user.id)
      return unless live_status_active?(user)

      user.clear_status!
    end

    def self.clear_owned_statuses
      owner_ids = Discourse.redis.smembers(OWNERS_KEY).map(&:to_i)
      return if owner_ids.empty?

      User
        .where(id: owner_ids)
        .includes(:user_status, :user_option)
        .each do |user|
          status = user.user_status
          user.clear_status! if status && live_emoji?(status.emoji)
        end

      Discourse.redis.srem(OWNERS_KEY, owner_ids)
    end

    # Reaps owned statuses whose user is no longer live in any room — the
    # backstop for exits that never hit leave/kick (crashed client, dead
    # network, sleeping laptop). Only statuses we set are candidates.
    def self.clear_stale_statuses(live_user_ids)
      return unless SiteSetting.enable_user_status

      owner_ids = Discourse.redis.smembers(OWNERS_KEY).map(&:to_i)
      stale_ids = owner_ids - live_user_ids
      return if stale_ids.empty?

      released_ids = []
      users_by_id = User.where(id: stale_ids).includes(:user_status).index_by(&:id)
      stale_ids.each do |user_id|
        user = users_by_id[user_id]
        status = user&.user_status

        if user.nil? || status.nil? || !live_emoji?(status.emoji)
          # Deleted user, or the status was since cleared/replaced: ownership
          # lapsed on its own.
          released_ids << user_id
        elsif status.set_at <= STALE_GRACE_PERIOD.ago
          user.clear_status!
          released_ids << user_id
        end
        # Within the grace window: a join may have raced this sweep's liveness
        # snapshot — the next run decides.
      end

      Discourse.redis.srem(OWNERS_KEY, released_ids) if released_ids.any?
    end

    def self.live_status_active?(user)
      status = user.user_status
      status && !status.expired? && live_emoji?(status.emoji)
    end

    def self.refresh_room_statuses(room)
      return unless SiteSetting.enable_user_status && SiteSetting.live_auto_status_enabled

      user_ids = Live::ParticipantTracker.human_user_ids(room.id)
      return if user_ids.empty?

      target_ids = owned_user_ids(user_ids)
      return if target_ids.empty?

      live_description = status_description(room)
      afk_description = status_description(room, afk: true)

      User
        .where(id: target_ids)
        .includes(:user_status, :user_option)
        .each do |user|
          next unless live_status_active?(user)

          update_owned_status(user, live_description, afk_description)
        end
    end

    def self.refresh_active_room_statuses
      return unless SiteSetting.enable_user_status && SiteSetting.live_auto_status_enabled

      owned_ids = Discourse.redis.smembers(OWNERS_KEY).map(&:to_i)
      return if owned_ids.empty?

      room_ids = Live::ParticipantTracker.recently_active_room_ids
      return if room_ids.empty?

      rooms = Live::Room.public_rooms.persistent.where(id: room_ids).to_a
      return if rooms.empty?

      owned_set = owned_ids.to_set
      states = Live::ParticipantTracker.room_states(rooms.map(&:id))
      descriptions_by_user_id = {}

      rooms.each do |room|
        state = states[room.id]
        next unless state

        target_ids =
          state.participant_ids.select do |user_id|
            user_id.positive? && owned_set.include?(user_id)
          end
        next if target_ids.empty?

        descriptions = [status_description(room), status_description(room, afk: true)]
        target_ids.each { |user_id| descriptions_by_user_id[user_id] = descriptions }
      end

      return if descriptions_by_user_id.empty?

      User
        .where(id: descriptions_by_user_id.keys)
        .includes(:user_status, :user_option)
        .each do |user|
          next unless live_status_active?(user)

          live_description, afk_description = descriptions_by_user_id[user.id]
          update_owned_status(user, live_description, afk_description)
        end
    end

    private_class_method def self.owned_user_ids(user_ids)
      membership =
        Discourse.redis.pipelined do |pipeline|
          user_ids.each { |user_id| pipeline.sismember(OWNERS_KEY, user_id) }
        end
      return [] if membership.nil?

      user_ids
        .zip(membership)
        .filter_map { |user_id, owned| user_id if owned == true || owned == 1 }
    end

    private_class_method def self.update_owned_status(user, live_description, afk_description)
      status = user.user_status
      description = status.emoji == AFK_EMOJI ? afk_description : live_description
      if status.ends_at.present? || status.description != description
        user.set_status!(description, status.emoji)
      end
    end

    # Statuses are visible site-wide, so a room's name only appears when every
    # potential status viewer can also see the room.
    private_class_method def self.room_name_visible_site_wide?(room)
      return false unless room.public? && !room.ephemeral? && SiteSetting.live_enabled?

      if SiteSetting.login_required
        SiteSetting.live_allowed_groups_map.intersect?(all_logged_in_groups)
      else
        SiteSetting.live_allowed_groups_map.include?(Group::AUTO_GROUPS[:anonymous_users])
      end
    end

    private_class_method def self.all_logged_in_groups
      @all_logged_in_groups ||= [
        Group::AUTO_GROUPS[:everyone],
        Group::AUTO_GROUPS[:logged_in_users],
        Group::AUTO_GROUPS[:trust_level_0],
      ].freeze
    end

    private_class_method def self.status_description(room, afk: false)
      prefix = afk ? "afk_" : ""
      if room_name_visible_site_wide?(room)
        I18n.t("live.user_status.#{prefix}in_room", room_name: room.name)
      else
        I18n.t("live.user_status.#{prefix}in_private_room")
      end
    end

    # Without an expiry to roll, an unchanged status needs no upsert — this
    # keeps the every-beat heartbeat call from republishing over message bus.
    # A matching status that still carries an ends_at (written before expiries
    # were dropped) must be rewritten, or it would expire out from under a
    # live user.
    private_class_method def self.set_status(user, description, emoji)
      status = user.user_status
      unless status && status.ends_at.nil? && status.description == description &&
               status.emoji == emoji
        user.set_status!(description, emoji)
      end

      Discourse.redis.sadd(OWNERS_KEY, user.id)
    end

    private_class_method def self.user_has_non_live_status?(user)
      status = user.user_status
      status && !status.expired? && !live_emoji?(status.emoji)
    end

    private_class_method def self.live_emoji?(emoji)
      [EMOJI, AFK_EMOJI].include?(emoji)
    end
  end
end
