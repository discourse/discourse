# frozen_string_literal: true

module Live
  class ParticipantTracker
    # Pre-rename key, kept so in-flight state survives the deploy.
    KEY_NAMESPACE = "voice:room"
    RECENTLY_ACTIVE_ROOMS_KEY = "voice:recently_active_rooms"
    ACTIVE_INGRESS_ROOMS_KEY = "live:active_ingress_rooms"
    INGRESS_INFO_FIELDS = %i[ingress_id user_id input_type mode created_at active].freeze
    SAFETY_TTL = 30.minutes.to_i
    AGENT_PRESENCE_TTL = 3.minutes.to_i
    RoomState =
      Data.define(:participant_ids, :participant_metadata, :pinned_transport, :recording_info)
    Roster = Data.define(:users, :reconnecting_ids, :resuming_ids)
    # Must outlive one client heartbeat interval (10s) plus request latency,
    # so a beat already in flight when the user leaves can't resurrect them.
    LEFT_TOMBSTONE_TTL = 15
    HAND_RAISE_COOLDOWN_SECONDS = 30
    # How long a client cut off from the server (a deploy, a network blip,
    # sleep) can stay silent and still resume its call. Mesh media keeps
    # flowing peer-to-peer meanwhile; leave/kick/takeover revoke explicitly.
    PARTICIPANT_SESSION_RESUME_WINDOW = 10.minutes.to_i

    # Purge-expired, existence check, capacity check, and add in one script:
    # a separate ZCARD followed by ZADD would let concurrent joiners race the
    # room past its cap. Members already present (even at capacity) refresh
    # rather than count as a new admission.
    ADD_WITHIN_CAPACITY = DiscourseRedis::EvalHelper.new <<~LUA
      local now = ARGV[1]
      local cutoff = ARGV[2]
      local capacity = tonumber(ARGV[3])
      local user_id = ARGV[4]
      local ttl = tonumber(ARGV[5])

      redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', '(' .. cutoff)

      if redis.call('ZSCORE', KEYS[1], user_id) then
        redis.call('ZADD', KEYS[1], now, user_id)
        redis.call('EXPIRE', KEYS[1], ttl)
        return 1
      end

      local humans = 0
      for _, member in ipairs(redis.call('ZRANGE', KEYS[1], 0, -1)) do
        if tonumber(member) > 0 then humans = humans + 1 end
      end
      if humans >= capacity then
        return -1
      end

      redis.call('ZADD', KEYS[1], now, user_id)
      redis.call('EXPIRE', KEYS[1], ttl)
      return 2
    LUA

    COMMIT_AGENT = DiscourseRedis::EvalHelper.new <<~LUA
      if redis.call('GET', KEYS[1]) ~= ARGV[1] then return 0 end
      redis.call('EXPIRE', KEYS[1], ARGV[2])
      redis.call('ZADD', KEYS[2], ARGV[3], ARGV[4])
      redis.call('HSET', KEYS[3], ARGV[4], ARGV[5])
      redis.call('HSET', KEYS[4], ARGV[4], ARGV[6])
      for index = 2, 4 do redis.call('EXPIRE', KEYS[index], ARGV[7]) end
      return 1
    LUA

    REVOKE_AGENT = DiscourseRedis::EvalHelper.new <<~LUA
      redis.call('DEL', KEYS[1])
      redis.call('ZREM', KEYS[2], ARGV[1])
      redis.call('HDEL', KEYS[3], ARGV[1])
      redis.call('HDEL', KEYS[4], ARGV[1])
      return 1
    LUA

    REMOVE_INGRESS_IF_MATCH = DiscourseRedis::EvalHelper.new <<~LUA
      local raw = redis.call('HGET', KEYS[1], ARGV[1])
      if not raw then return 0 end
      if ARGV[2] ~= '' then
        local stored = cjson.decode(raw)
        if tostring(stored.ingress_id) ~= ARGV[2] then return 0 end
      end
      redis.call('HDEL', KEYS[1], ARGV[1])
      if redis.call('HLEN', KEYS[1]) == 0 and redis.call('HLEN', KEYS[2]) == 0 then
        redis.call('SREM', KEYS[3], ARGV[3])
      end
      return 1
    LUA

    UPDATE_INGRESS_ACTIVE_IF_MATCH = DiscourseRedis::EvalHelper.new <<~LUA
      local raw = redis.call('HGET', KEYS[1], ARGV[1])
      if not raw then return 0 end
      local stored = cjson.decode(raw)
      if tostring(stored.ingress_id) ~= ARGV[2] then return 0 end
      stored.active = (ARGV[3] == '1')
      redis.call('HSET', KEYS[1], ARGV[1], cjson.encode(stored))
      return 1
    LUA

    class << self
      # Admission and invalidation share an atomic boundary so a stale provider
      # snapshot cannot restore presence after a moderator has revoked it.
      def commit_agent(room_id, user_id, session_key:, proof:, ttl:, metadata:, sid:)
        score =
          Time.now.to_f + [AGENT_PRESENCE_TTL - SiteSetting.live_participant_ttl_seconds, 0].max
        keys = [session_key, key(room_id), metadata_key(room_id), livekit_sid_key(room_id)]
        committed =
          COMMIT_AGENT.eval(
            redis.without_namespace,
            keys.map { |name| redis.namespace_key(name) },
            [proof, ttl, score, user_id, metadata.to_json, sid.to_s, SAFETY_TTL],
          ) == 1
        touch_recently_active(room_id) if committed
        committed
      end

      def revoke_agent(room_id, user_id, session_key:)
        keys = [session_key, key(room_id), metadata_key(room_id), livekit_sid_key(room_id)]
        REVOKE_AGENT.eval(
          redis.without_namespace,
          keys.map { |name| redis.namespace_key(name) },
          [user_id],
        )
        touch_recently_active(room_id)
      end

      def add(room_id, user_id, migrated: false)
        return if user_id.to_i.zero?

        score = Time.now.to_f
        # Agents are verified by the minute sweep, not browser heartbeats.
        score += [
          AGENT_PRESENCE_TTL - SiteSetting.live_participant_ttl_seconds,
          0,
        ].max if user_id.to_i.negative?
        redis.zadd(key(room_id), score, user_id)
        redis.expire(key(room_id), SAFETY_TTL)
        redis.expire(metadata_key(room_id), SAFETY_TTL)
        touch_recently_active(room_id)
      rescue Redis::CommandError => e
        raise if e.message.exclude?("WRONGTYPE") || migrated
        redis.del(key(room_id))
        add(room_id, user_id, migrated: true)
      end

      # Capacity-enforced admission for join. Returns :existing when the user
      # already holds a slot (refreshed, even in a full room), :added when a
      # free slot was taken, and :full when the room is at capacity.
      # Session-attested refreshes (heartbeat, reconnect token) use plain
      # `add`: their slot was granted by an earlier admission.
      def add_within_capacity(room_id, user_id, capacity, migrated: false)
        return :full if user_id.to_i <= 0

        now = Time.now.to_f
        cutoff = now - SiteSetting.live_participant_ttl_seconds
        result =
          ADD_WITHIN_CAPACITY.eval(
            redis.without_namespace,
            [redis.namespace_key(key(room_id))],
            [now, cutoff, capacity.to_i, user_id, SAFETY_TTL],
          )

        return :full if result == -1

        redis.expire(metadata_key(room_id), SAFETY_TTL)
        touch_recently_active(room_id)
        result == 1 ? :existing : :added
      rescue Redis::CommandError => e
        raise if e.message.exclude?("WRONGTYPE") || migrated
        redis.del(key(room_id))
        add_within_capacity(room_id, user_id, capacity, migrated: true)
      end

      def remove(room_id, user_id)
        redis.zrem(key(room_id), user_id)
        redis.hdel(metadata_key(room_id), user_id)
        revoke_participant_session(room_id, user_id)
        touch_recently_active(room_id)
      end

      # Server-attested participant session: minted synchronously by join (and
      # rotated by livekit_token), so signaling authority never depends on the
      # eventually-consistent roster broadcast. Rotating on every mint is what
      # invalidates a pre-leave session after a rejoin.
      def create_participant_session!(room_id, user_id)
        session_id = SecureRandom.hex(16)
        redis.setex(participant_session_key(room_id, user_id), participant_session_ttl, session_id)
        session_id
      end

      def valid_participant_session?(room_id, user_id, session_id)
        return false if session_id.blank?

        stored = redis.get(participant_session_key(room_id, user_id))
        return false if stored.blank?

        ActiveSupport::SecurityUtils.secure_compare(stored, session_id.to_s)
      end

      def participant_session?(room_id, user_id)
        redis.exists?(participant_session_key(room_id, user_id))
      end

      def refresh_participant_session(room_id, user_id)
        redis.expire(participant_session_key(room_id, user_id), participant_session_ttl)
      end

      def revoke_participant_session(room_id, user_id)
        redis.del(participant_session_key(room_id, user_id))
      end

      # Outlives presence so a heartbeat resuming after an outage can
      # self-heal presence instead of being expelled from a call whose media
      # never stopped.
      def participant_session_ttl
        [PARTICIPANT_SESSION_RESUME_WINDOW, SiteSetting.live_participant_ttl_seconds.to_i * 2].max
      end

      # No humans present, and none who could still resume a mesh call. LiveKit
      # reports departures itself, so its rooms ignore resuming members.
      def vacant?(room_id)
        return false if human_user_ids(room_id).any?

        pinned_transport(room_id) == "livekit" || resuming_user_ids(room_id).empty?
      end

      # Members whose presence lapsed while their participant session is still
      # resumable: likely cut off from the server rather than gone, so clients
      # keep their existing media connections instead of tearing them down.
      def resuming_user_ids(room_id)
        resumable_user_ids(room_id, user_ids(room_id))
      end

      # Present members plus resumable ones in a mesh call, whose media keeps
      # flowing and so must stay listed (flagged reconnecting). One presence
      # read feeds both, so a lapse mid-read can't list someone twice.
      # resuming_ids ignores the transport, as clients keep peers by it.
      def roster(room_id)
        present_ids = user_ids(room_id)
        resuming_ids = resumable_user_ids(room_id, present_ids)
        shown_ids = shows_reconnecting?(pinned_transport(room_id)) ? resuming_ids : []
        users = User.where(id: present_ids + shown_ids).to_a

        Roster.new(users:, reconnecting_ids: users.map(&:id) & shown_ids, resuming_ids:)
      end

      # The roster's reconnecting members for many rooms at once, from states
      # room_states already read: one round trip, none when nobody has lapsed.
      def reconnecting_ids_by_room(room_states)
        pairs =
          room_states.flat_map do |room_id, state|
            next [] if !shows_reconnecting?(state.pinned_transport)

            lapsed_ids(state.participant_metadata.keys, state.participant_ids).map do |id|
              [room_id, id]
            end
          end

        holding_session(pairs).group_by(&:first).transform_values { |found| found.map(&:last) }
      end

      # Short-lived tombstone for a deliberate departure (leave/kick), letting
      # presence-refreshing endpoints distinguish a racing in-flight heartbeat
      # (dropped) from an intentional return (join clears it). Purely
      # time-bounded — an expired tombstone costs nothing but exposure to the
      # race it exists to close.
      def mark_left(room_id, user_id)
        redis.setex(left_key(room_id, user_id), LEFT_TOMBSTONE_TTL, "1")
      end

      def clear_left(room_id, user_id)
        redis.del(left_key(room_id, user_id))
      end

      def recently_left?(room_id, user_id)
        redis.exists?(left_key(room_id, user_id))
      end

      # The SID of the user's current LiveKit media session, recorded from
      # participant_joined webhooks. On a quick disconnect/rejoin the old
      # session's departure event can arrive after the new session is already
      # up — `gone_at` can't catch that (the rejoin predates the disconnect),
      # but a SID mismatch can.
      def set_livekit_sid(room_id, user_id, sid)
        return if sid.blank?
        redis.hset(livekit_sid_key(room_id), user_id, sid)
        redis.expire(livekit_sid_key(room_id), SAFETY_TTL)
      end

      def livekit_sid(room_id, user_id)
        redis.hget(livekit_sid_key(room_id), user_id)
      end

      def clear_livekit_sids(room_id)
        redis.del(livekit_sid_key(room_id))
      end

      # Reconcile-only early expiry (LiveKit webhooks): backdates the member's
      # presence so it drops out of the roster through the exact same TTL
      # filter a lapsed heartbeat uses. Metadata is kept — session bookkeeping
      # stays with CloseOrphanedSessions. Never creates presence (ZADD XX) and
      # skips members whose presence was refreshed after `gone_at` (a
      # reconnect racing the event). Returns whether anything was expired.
      def expire_presence(room_id, user_id, gone_at: nil)
        # ZSCORE is not on DiscourseRedis's namespaced-command list, so it
        # would silently read an un-namespaced key; ZRANGE is, and rooms are
        # small (bounded by max_participants).
        score = redis.zrange(key(room_id), 0, -1, withscores: true).to_h[user_id.to_s]
        return false if score.nil?
        return false if user_id.to_i.positive? && gone_at && score > gone_at.to_f

        expired_score = Time.now.to_f - SiteSetting.live_participant_ttl_seconds - 1
        redis.zadd(key(room_id), [score, expired_score].min, user_id, xx: true)
        touch_recently_active(room_id)
        true
      end

      def list(room_id)
        ids = user_ids(room_id)
        User.where(id: ids)
      end

      def room_states(room_ids)
        room_ids = room_ids.map(&:to_i).uniq
        return {} if room_ids.empty?

        cutoff = Time.now.to_f - SiteSetting.live_participant_ttl_seconds
        participant_futures = {}
        metadata_futures = {}
        scalar_future = nil

        pipeline_result =
          redis.pipelined do |pipeline|
            room_ids.each do |room_id|
              participant_futures[room_id] = pipeline.zrangebyscore(key(room_id), cutoff, "+inf")
              metadata_futures[room_id] = pipeline.hgetall(metadata_key(room_id))
            end

            scalar_future =
              pipeline.mget(
                *room_ids.flat_map { |room_id| [transport_key(room_id), recording_key(room_id)] },
              )
          end

        return room_states_individually(room_ids) if pipeline_result.nil?

        scalar_values = scalar_future.value.each_slice(2).to_a
        room_ids.each_with_index.to_h do |room_id, index|
          transport, raw_recording = scalar_values[index]
          [
            room_id,
            RoomState.new(
              participant_ids: participant_futures[room_id].value.map(&:to_i).reject(&:zero?),
              participant_metadata: deserialize_all_metadata(metadata_futures[room_id].value),
              pinned_transport: transport,
              recording_info: deserialize_recording(raw_recording),
            ),
          ]
        end
      rescue Redis::CommandError => error
        raise if error.message.exclude?("WRONGTYPE")

        room_states_individually(room_ids)
      end

      def user_ids(room_id, migrated: false)
        cutoff = Time.now.to_f - SiteSetting.live_participant_ttl_seconds
        redis.zrangebyscore(key(room_id), cutoff, "+inf").map(&:to_i).reject(&:zero?)
      rescue Redis::CommandError => e
        raise if e.message.exclude?("WRONGTYPE") || migrated
        redis.del(key(room_id))
        user_ids(room_id, migrated: true)
      end

      def human_user_ids(room_id)
        user_ids(room_id).select(&:positive?)
      end

      def agent_user_ids(room_id)
        user_ids(room_id).select(&:negative?)
      end

      def last_heartbeat_at(room_id, user_id)
        metadata = get_metadata(room_id, user_id)
        ts = metadata[:last_heartbeat_at]
        ts ? Time.at(ts) : nil
      end

      def clear(room_id)
        known_ids = redis.hkeys(metadata_key(room_id)).map(&:to_i).select(&:positive?)
        known_ids.each { |user_id| redis.del(hand_raise_cooldown_key(room_id, user_id)) }
        redis.del(key(room_id))
        redis.del(metadata_key(room_id))
        redis.del(session_speakers_key(room_id))
        redis.del(fingerprint_key(room_id))
        redis.del(transport_key(room_id))
        redis.del(recording_key(room_id))
        redis.del(livekit_sid_key(room_id))
        clear_ingresses(room_id)
      end

      # Never resets an existing timestamp — queue position is first-come.
      # Returns false when already raised so callers can skip re-broadcasting.
      def raise_hand(room_id, user_id)
        metadata = get_metadata(room_id, user_id)
        return false if metadata[:hand_raised_at]

        metadata[:hand_raised_at] = Time.now.to_f
        update_metadata(room_id, user_id, metadata)
        true
      end

      def lower_hand(room_id, user_id)
        metadata = get_metadata(room_id, user_id)
        return false unless metadata.delete(:hand_raised_at)

        update_metadata(room_id, user_id, metadata)
        true
      end

      def set_hand_raise_cooldown(room_id, user_id, seconds: HAND_RAISE_COOLDOWN_SECONDS)
        redis.setex(hand_raise_cooldown_key(room_id, user_id), seconds.to_i, "1")
      end

      def hand_raise_cooldown_remaining(room_id, user_id)
        ttl = redis.ttl(hand_raise_cooldown_key(room_id, user_id)).to_i
        ttl.positive? ? ttl : 0
      end

      def clear_hand_raise_cooldown(room_id, user_id)
        redis.del(hand_raise_cooldown_key(room_id, user_id))
      end

      # Temporary stage speakers. The grant belongs to the room's live
      # instance rather than to a presence, so it survives a leave and rejoin
      # and ends when the room empties.
      def add_session_speaker(room_id, user_id)
        redis.sadd(session_speakers_key(room_id), user_id)
        redis.expire(session_speakers_key(room_id), SAFETY_TTL)
      end

      def remove_session_speaker(room_id, user_id)
        redis.srem(session_speakers_key(room_id), user_id).to_i > 0
      end

      def session_speaker?(room_id, user_id)
        redis.sismember(session_speakers_key(room_id), user_id)
      end

      def clear_session_speakers(room_id)
        redis.del(session_speakers_key(room_id))
      end

      # A pending invitation is part of the invitee's roster entry, so it
      # ends with their presence and the roster never shows one that can no
      # longer be accepted.
      def set_speak_invitation(room_id, user_id, inviter:)
        now = Time.now.to_f
        metadata = get_metadata(room_id, user_id)
        metadata[:speak_invited_at] = now
        metadata[:speak_invited_by] = inviter.username
        metadata[:speak_invited_by_id] = inviter.id
        update_metadata(room_id, user_id, metadata)

        { inviter_id: inviter.id, inviter_username: inviter.username, invited_at: now }
      end

      def speak_invitation(room_id, user_id)
        metadata = get_metadata(room_id, user_id)
        return nil if metadata[:speak_invited_at].blank?

        {
          inviter_id: metadata[:speak_invited_by_id],
          inviter_username: metadata[:speak_invited_by],
          invited_at: metadata[:speak_invited_at],
        }
      end

      def clear_speak_invitation(room_id, user_id)
        metadata = get_metadata(room_id, user_id)
        had_invitation = [
          metadata.delete(:speak_invited_at),
          metadata.delete(:speak_invited_by),
          metadata.delete(:speak_invited_by_id),
        ].any?
        update_metadata(room_id, user_id, metadata) if had_invitation
        had_invitation
      end

      def update_metadata(room_id, user_id, metadata)
        redis.hset(metadata_key(room_id), user_id, metadata.to_json)
        redis.expire(metadata_key(room_id), SAFETY_TTL)
      end

      def get_metadata(room_id, user_id)
        raw = redis.hget(metadata_key(room_id), user_id)
        return {} if raw.nil?
        JSON.parse(raw, symbolize_names: true)
      end

      def get_all_metadata(room_id)
        deserialize_all_metadata(redis.hgetall(metadata_key(room_id)))
      end

      # A stable hash of the live (TTL-filtered) membership plus the metadata
      # that clients render. `last_heartbeat_at` is excluded so the fingerprint
      # only changes when something a client would actually display changes —
      # otherwise every 10s heartbeat would look like a change.
      def participants_fingerprint(room_id)
        metadata = get_all_metadata(room_id)
        payload =
          user_ids(room_id).sort.map do |id|
            [id, (metadata[id] || {}).except(:last_heartbeat_at).sort.to_h]
          end
        Digest::MD5.hexdigest([payload, resuming_user_ids(room_id).sort].to_json)
      end

      # Atomically store the new fingerprint and return the previous one, so a
      # single caller (whichever heartbeat observes the change first) can decide
      # to broadcast while concurrent heartbeats see their own value and skip it.
      def swap_fingerprint(room_id, fingerprint)
        previous = redis.getset(fingerprint_key(room_id), fingerprint)
        redis.expire(fingerprint_key(room_id), SAFETY_TTL)
        previous
      end

      def update_fingerprint(room_id, fingerprint = nil)
        fingerprint ||= participants_fingerprint(room_id)
        redis.set(fingerprint_key(room_id), fingerprint, ex: SAFETY_TTL)
      end

      # The transport pin ("mesh" | "livekit") holds a room instance to one
      # transport for its whole life: joiners after the first ignore current
      # settings, so a call is never split across transports. `SET NX` makes
      # the first join win under a race. The TTL (refreshed by every
      # join/heartbeat) matches the participant session so members resuming
      # after an outage find their transport still pinned; vacant rooms are
      # unpinned explicitly by the minute sweep.
      def pin_transport!(room_id, transport)
        redis.set(transport_key(room_id), transport, nx: true, ex: transport_pin_ttl)
        refresh_transport_pin(room_id)
        pinned_transport(room_id) || transport
      end

      def pinned_transport(room_id)
        redis.get(transport_key(room_id))
      end

      def refresh_transport_pin(room_id)
        redis.expire(transport_key(room_id), transport_pin_ttl)
        # An active recording rides the same heartbeat: its TTL is only a
        # backstop for a room whose call died without a clean teardown.
        redis.expire(recording_key(room_id), SAFETY_TTL)
        redis.expire(session_speakers_key(room_id), SAFETY_TTL)
      end

      def clear_transport_pin(room_id)
        redis.del(transport_key(room_id))
        # A recording is a property of the live room instance; when the
        # instance ends, so does anything the SFU was capturing.
        redis.del(recording_key(room_id))
      end

      def set_recording(room_id, info)
        redis.set(recording_key(room_id), info.to_json, ex: SAFETY_TTL)
      end

      def recording(room_id)
        deserialize_recording(redis.get(recording_key(room_id)))
      end

      def clear_recording(room_id)
        redis.del(recording_key(room_id))
      end

      # Whitelists non-secret metadata fields so stream_key and URL can never
      # be persisted in Redis. Kept without a TTL until LiveKit confirms
      # deletion or absence so outages cannot orphan reusable stream keys.
      def set_ingress(room_id, user_id, info)
        sanitized = info.symbolize_keys.slice(*INGRESS_INFO_FIELDS)
        redis.hset(ingresses_key(room_id), user_id, sanitized.to_json)
        redis.sadd(ACTIVE_INGRESS_ROOMS_KEY, room_id)
      end

      def get_ingress(room_id, user_id)
        raw = redis.hget(ingresses_key(room_id), user_id)
        return nil if raw.nil?

        JSON.parse(raw, symbolize_names: true)
      end

      def get_all_ingresses(room_id)
        redis
          .hgetall(ingresses_key(room_id))
          .transform_keys(&:to_i)
          .transform_values { |value| JSON.parse(value, symbolize_names: true) }
      end

      def remove_ingress(room_id, user_id, ingress_id: nil)
        keys = [
          ingresses_key(room_id),
          pending_ingress_revocations_key(room_id),
          ACTIVE_INGRESS_ROOMS_KEY,
        ]
        REMOVE_INGRESS_IF_MATCH.eval(
          redis.without_namespace,
          keys.map { |name| redis.namespace_key(name) },
          [user_id.to_s, ingress_id.to_s, room_id.to_s],
        ) == 1
      end

      def update_ingress_active(room_id, user_id, ingress_id:, active:)
        UPDATE_INGRESS_ACTIVE_IF_MATCH.eval(
          redis.without_namespace,
          [redis.namespace_key(ingresses_key(room_id))],
          [user_id.to_s, ingress_id.to_s, active ? "1" : "0"],
        ) == 1
      end

      def add_pending_ingress_revocation(room_id, ingress_id, user_id:)
        return if ingress_id.blank?

        entry = { ingress_id: ingress_id.to_s, user_id: user_id.to_i, revoked_at: Time.now.to_f }
        redis.hset(pending_ingress_revocations_key(room_id), ingress_id.to_s, entry.to_json)
        redis.sadd(ACTIVE_INGRESS_ROOMS_KEY, room_id)
      end

      def pending_ingress_revocations(room_id)
        redis
          .hgetall(pending_ingress_revocations_key(room_id))
          .values
          .map { |value| JSON.parse(value, symbolize_names: true) }
      end

      def remove_pending_ingress_revocation(room_id, ingress_id)
        return if ingress_id.blank?

        redis.hdel(pending_ingress_revocations_key(room_id), ingress_id.to_s)
        prune_active_ingress_room(room_id)
      end

      def clear_ingresses(room_id)
        redis.del(ingresses_key(room_id))
        redis.del(pending_ingress_revocations_key(room_id))
        redis.srem(ACTIVE_INGRESS_ROOMS_KEY, room_id)
      end

      def active_ingress_room_ids
        redis.smembers(ACTIVE_INGRESS_ROOMS_KEY).map(&:to_i).reject(&:zero?)
      end

      def transport_pin_ttl
        participant_session_ttl
      end

      def touch_recently_active(room_id)
        redis.zadd(RECENTLY_ACTIVE_ROOMS_KEY, Time.now.to_f, room_id)
      end

      # Rooms whose membership changed within the safety window. This includes
      # rooms that have since emptied — whose participants key no longer exists
      # in Redis — so the republish backstop can keep re-asserting their empty
      # state to clients that missed the final leave broadcast.
      def recently_active_room_ids
        cutoff = Time.now.to_f - SAFETY_TTL
        redis.zremrangebyscore(RECENTLY_ACTIVE_ROOMS_KEY, "-inf", "(#{cutoff}")
        redis.zrangebyscore(RECENTLY_ACTIVE_ROOMS_KEY, cutoff, "+inf").map(&:to_i)
      end

      private

      def resumable_user_ids(room_id, present_ids)
        candidates = lapsed_ids(redis.hkeys(metadata_key(room_id)).map(&:to_i), present_ids)
        holding_session(candidates.map { |id| [room_id, id] }).map(&:last)
      end

      # Mesh calls always pin their transport, and the pin outlives every
      # session; LiveKit reports departures itself, and a cleared pin leaves
      # sessions behind that no call can resume.
      def shows_reconnecting?(transport)
        transport == "mesh"
      end

      def lapsed_ids(metadata_ids, present_ids)
        present = present_ids.to_set
        metadata_ids.select { |id| id.positive? && present.exclude?(id) }
      end

      # [room_id, user_id] pairs whose participant session is still live.
      def holding_session(pairs)
        return [] if pairs.empty?

        exists =
          redis.pipelined do |pipeline|
            pairs.each { |room_id, id| pipeline.exists(participant_session_key(room_id, id)) }
          end
        pairs.zip(exists).filter_map { |pair, count| pair if count.to_i > 0 }
      end

      def deserialize_all_metadata(raw)
        raw
          .transform_keys(&:to_i)
          .transform_values { |value| JSON.parse(value, symbolize_names: true) }
      end

      def deserialize_recording(raw)
        raw.present? ? JSON.parse(raw, symbolize_names: true) : nil
      end

      def room_states_individually(room_ids)
        room_ids.index_with do |room_id|
          RoomState.new(
            participant_ids: user_ids(room_id),
            participant_metadata: get_all_metadata(room_id),
            pinned_transport: pinned_transport(room_id),
            recording_info: recording(room_id),
          )
        end
      end

      def redis
        @redis ||= Discourse.redis
      end

      def key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:participants"
      end

      def metadata_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:metadata"
      end

      def fingerprint_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:fingerprint"
      end

      def transport_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:transport"
      end

      def recording_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:recording"
      end

      def left_key(room_id, user_id)
        "#{KEY_NAMESPACE}:#{room_id}:left:#{user_id}"
      end

      def participant_session_key(room_id, user_id)
        "#{KEY_NAMESPACE}:#{room_id}:participant_session:#{user_id}"
      end

      def livekit_sid_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:livekit_sids"
      end

      def hand_raise_cooldown_key(room_id, user_id)
        "#{KEY_NAMESPACE}:#{room_id}:hand_cooldown:#{user_id}"
      end

      def session_speakers_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:session_speakers"
      end

      def ingresses_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:ingresses"
      end

      def pending_ingress_revocations_key(room_id)
        "#{KEY_NAMESPACE}:#{room_id}:pending_ingress_revocations"
      end

      def prune_active_ingress_room(room_id)
        if redis.hlen(ingresses_key(room_id)).to_i.zero? &&
             redis.hlen(pending_ingress_revocations_key(room_id)).to_i.zero?
          redis.srem(ACTIVE_INGRESS_ROOMS_KEY, room_id)
        end
      end
    end
  end
end
