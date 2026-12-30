# frozen_string_literal: true

# name: live
# about: Voice and video rooms powered by WebRTC inside Discourse
# version: 0.1
# authors: Discourse Contributors
# url: https://github.com/discourse/discourse/tree/main/plugins/live

require "discourse_voice_assets"

# The large media assets (wasm engines, ML models, vendored SDK bundles) ship
# in the discourse_voice_assets gem under stable filenames. Link its vendor
# tree into the plugin's public dir — gitignored, rebuilt on every boot — at a
# gem-version-stamped path: /plugins/ assets are cached long-term as
# immutable, so the versioned URL is what busts caches on a gem bump. The
# client learns the current base path from the site serializer.
live_javascripts_dir = File.join(__dir__, "public", "javascripts")
FileUtils.mkdir_p(live_javascripts_dir)
Dir
  .children(live_javascripts_dir)
  .each do |entry|
    if entry != DiscourseVoiceAssets::VERSION
      FileUtils.rm_rf(File.join(live_javascripts_dir, entry))
    end
  end
Discourse::Utils.atomic_ln_s(
  DiscourseVoiceAssets.vendor_path,
  File.join(live_javascripts_dir, DiscourseVoiceAssets::VERSION),
)

enabled_site_setting :live_enabled

register_svg_icon "microphone-lines"
register_svg_icon "lock"
register_svg_icon "phone"
register_svg_icon "waveform"
register_svg_icon "ear-listen"
register_svg_icon "volume-high"
register_svg_icon "microphone"
register_svg_icon "microphone-slash"
register_svg_icon "volume-xmark"
register_svg_icon "walkie-talkie"
register_svg_icon "discourse-sparkles"
register_svg_icon "keyboard"
register_svg_icon "phone-slash"
register_svg_icon "phone-volume"
register_svg_icon "podcast"
register_svg_icon "handshake"
register_svg_icon "users"
register_svg_icon "user-group"
register_svg_icon "compass"
register_svg_icon "calendar"
register_svg_icon "house"
register_svg_icon "bullhorn"
register_svg_icon "star"
register_svg_icon "moon"
register_svg_icon "sun"
register_svg_icon "people-group"
register_svg_icon "calendar-week"
register_svg_icon "trophy"
register_svg_icon "clock"
register_svg_icon "video"
register_svg_icon "video-slash"
register_svg_icon "display"
register_svg_icon "far-square"
register_svg_icon "far-square-check"
register_svg_icon "expand"
register_svg_icon "compress"
register_svg_icon "far-comment"
register_svg_icon "comment-slash"
register_svg_icon "paper-plane"
register_svg_icon "xmark"
register_svg_icon "up-right-from-square"
register_svg_icon "person-chalkboard"
register_svg_icon "table-cells"
register_svg_icon "wand-magic-sparkles"
register_svg_icon "circle-check"
register_svg_icon "circle-xmark"
register_svg_icon "triangle-exclamation"
register_svg_icon "hand"
register_svg_icon "check"
register_svg_icon "record-vinyl"
register_svg_icon "flag"
register_svg_icon "thumbs-up"
register_svg_icon "thumbs-down"
register_svg_icon "ban"
register_svg_icon "user-plus"
register_svg_icon "circle-nodes"
register_svg_icon "magnet"
register_svg_icon "copy"
register_svg_icon "closed-captioning"
register_svg_icon "far-closed-captioning"
register_svg_icon "stop"
register_svg_icon "far-file-lines"
register_svg_icon "stethoscope"
register_svg_icon "network-wired"
register_svg_icon "arrow-right-arrow-left"
register_svg_icon "server"
register_svg_icon "tower-broadcast"
register_asset "stylesheets/common/live.scss"
register_asset "stylesheets/common/live-room-page.scss"
register_asset "stylesheets/common/live-chat.scss"
register_asset "stylesheets/common/live-onebox.scss"
register_asset "stylesheets/common/live-admin.scss", :admin

add_admin_route "live.admin.title", "live", use_new_show_route: true

require_relative "lib/live"

after_initialize do
  register_admin_feature_summary("live", "Live::AdminSummary")

  register_stat("live_users", expose_via_api: true) { Live::Statistics.about_users }

  SeedFu.fixture_paths << Rails.root.join("plugins/live/db/fixtures").to_s

  require_relative "lib/live/user_extension"

  Discourse::Application.routes.append { mount ::Live::Engine, at: "/live" }

  reloadable_patch do
    Guardian.prepend Live::GuardianExtension
    User.include Live::UserExtension
  end

  register_reviewable_type ReviewableLiveUser

  register_notification_visibility_rule(types: [:live_invitation]) do |guardian|
    room_id = Notification::Feed.data_id("room_id")
    rooms = Live::Room.visible_to(guardian).unscope(where: :ephemeral)

    Notification::Feed.exists(rooms.where("live_rooms.id = #{room_id}"))
  end

  # Chat snapshots the hashtag orderings into Site.markdown_additional_options
  # at its own after_initialize, which runs before this one (plugins load
  # alphabetically) — refresh it so chat transcripts quoted inside posts can
  # cook room hashtags too. The snapshot also bakes in each source's enabled?
  # state, so it must be refreshed again when live_enabled toggles.
  def self.refresh_chat_hashtag_configurations
    return unless defined?(::Chat) && Site.markdown_additional_options["chat"]

    Site.markdown_additional_options["chat"][
      :hashtag_configurations
    ] = HashtagAutocompleteService.contexts_with_ordered_types
  end

  # Rooms rank below chat channels (200) but above categories (100) in the
  # chat composer, and below everything (category 100, tag 50, channel 10) in
  # the topic composer, so a bare #slug in a post still means the category.
  register_hashtag_data_source(Live::RoomHashtagDataSource)
  register_hashtag_type_priority_for_context("room", "chat-composer", 150)
  register_hashtag_type_priority_for_context("room", "topic-composer", 5)
  refresh_chat_hashtag_configurations

  reloadable_patch do
    Oneboxer.register_local_handler("live/page") do |url, route|
      Live::OneboxHandler.handle(url, route)
    end

    InlineOneboxer.register_local_handler("live/page") do |url, route|
      Live::InlineOneboxHandler.handle(url, route)
    end
  end

  # Gates the user-card call button: the viewer needs the direct-call
  # permission and the target must be callable by them — live-room access,
  # not the viewer themselves or a bot, and not screened out by the target's
  # mute, ignore, or personal message preferences.
  add_to_serializer(
    :user_card,
    :live_can_call,
    include_condition: -> { scope.can_start_live_call? },
  ) { scope.can_call_live_user?(object) }

  add_to_serializer(:current_user, :live_can_send_files) { scope.can_send_live_file? }
  add_to_serializer(:current_user, :live_can_start_call) { scope.can_start_live_call? }

  add_to_serializer(:site, :live_file_transfers_available) do
    SiteSetting.live_enabled? && SiteSetting.live_file_transfer_allowed_groups_map.present?
  end

  add_to_serializer(:current_user, :live_can_record_locally) { scope.can_record_live_locally? }

  # Lets the client decide whether to render the rooms sidebar for anonymous
  # visitors without exposing the configured group ids.
  add_to_serializer(:site, :live_public_access) { scope.live_public_access? }

  # Base URL for the gem-vendored media assets (see the symlink setup above).
  # Version-stamped so a gem bump busts the immutable /plugins/ caches; the
  # client builds every asset URL from this, so filenames can stay stable.
  add_to_serializer(:site, :live_assets_path) do
    "/plugins/live/javascripts/#{DiscourseVoiceAssets::VERSION}"
  end

  # Gates the room-form SFU checkbox only — the client never needs the policy
  # enum itself, and a live room's transport is learned at join, not here.
  add_to_serializer(:site, :live_livekit_per_room_available) do
    SiteSetting.live_livekit_room_policy == "per_room" && Live::Livekit.configured?
  end

  # Gates the room-form media checkbox: with neither capability granted to any
  # group, a room-level media toggle would decide nothing. The per-user rights
  # themselves ride on each room's serialization instead.
  add_to_serializer(:site, :live_video_available) do
    SiteSetting.live_video_allowed_groups.present? ||
      SiteSetting.live_screen_share_allowed_groups.present?
  end

  add_to_serializer(:site, :live_reaction_emojis) { Live::Reactions.emojis }
  add_to_serializer(:site, :live_reactions_allow_any_emoji) { Live::Reactions.allow_any_emoji? }

  Live::DefaultRoomSeeder.ensure! if SiteSetting.live_enabled?
  Live::AgentBot.ensure! if SiteSetting.live_enabled?

  add_to_serializer(:site, :live_livekit_agent_bot_id) do
    Live::AgentBot.user&.id if scope.can_invite_live_agents? && Live::AgentBot.available?
  end

  # This can't live in the on(:site_setting_changed) handler below: plugin
  # event handlers are skipped while the plugin is disabled, which silently
  # covers the disabling transition itself.
  on_enabled_change do |_old_value, new_value|
    if new_value && SiteSetting.live_badges_enabled
      Live::BadgeGranterHooks.enable_all!
    else
      Live::BadgeGranterHooks.disable_all!
    end
    Live::DefaultRoomSeeder.ensure! if new_value
    new_value ? Live::AgentBot.ensure! : Live::AgentManager.stop_all!
    Live::IngressManager.stop_all! unless new_value
    clear_all_live_statuses unless new_value
    refresh_chat_hashtag_configurations
  end

  on(:user_destroyed) do |user|
    # Sessions are analytics history and survive user deletion (the stats
    # endpoints tolerate the dangling user_id). Rooms must stay owned, so
    # they move to the system user; the roster and per-pair contact rows are
    # meaningless without the user.
    Live::Room.where(creator_id: user.id).update_all(creator_id: Discourse.system_user.id)
    Live::RoomMembership.where(user_id: user.id).delete_all
    Live::CoPresence.where("user_id_1 = :id OR user_id_2 = :id", id: user.id).delete_all
  end

  on(:site_setting_changed) do |name, _old_value, new_value|
    if name.to_sym == :live_livekit_agent_enabled
      new_value ? Live::AgentBot.ensure! : Live::AgentManager.stop_all!
    end
    Live::IngressManager.stop_all! if name.to_sym == :live_livekit_ingress_enabled && !new_value
    if name.to_sym == :live_badges_enabled
      if new_value && SiteSetting.live_enabled
        Live::BadgeGranterHooks.enable_all!
      else
        Live::BadgeGranterHooks.disable_all!
      end
    end

    clear_all_live_statuses if name.to_sym == :live_auto_status_enabled && !new_value
    Live::UserStatusManager.clear_owned_statuses if name.to_sym == :enable_user_status && new_value
    if %i[live_allowed_groups login_required].include?(name.to_sym)
      Live::UserStatusManager.refresh_active_room_statuses
    end

    # Surface a bad URL or key pair on the admin status panel within seconds
    # of saving, not at the first user's failed join.
    livekit_settings = %i[
      live_livekit_url
      live_livekit_api_key
      live_livekit_api_secret
      live_livekit_room_policy
      live_livekit_mesh_fallback
      live_livekit_ingress_enabled
    ]
    Jobs.enqueue(:live_livekit_probe) if livekit_settings.include?(name.to_sym)
  end

  def self.clear_all_live_statuses
    UserStatus
      .where(emoji: [Live::UserStatusManager::EMOJI, Live::UserStatusManager::AFK_EMOJI])
      .find_each { |status| User.find_by(id: status.user_id)&.clear_status! }
  end
end
