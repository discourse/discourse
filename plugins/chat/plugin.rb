# frozen_string_literal: true

# name: chat
# about: Adds chat functionality to your site so it can natively support both long-form and short-form communication needs of your online community
# meta_topic_id: 230881
# version: 0.4
# authors: Kane York, Mark VanLandingham, Martin Brennan, Joffrey Jaffeux
# url: https://github.com/discourse/discourse/tree/main/plugins/chat
# meta_topic_id: 230881

enabled_site_setting :chat_enabled

register_asset "stylesheets/colors.scss", :color_definitions
register_asset "stylesheets/mixins/index.scss"
register_asset "stylesheets/common/index.scss"
register_asset "stylesheets/desktop/index.scss", :desktop
register_asset "stylesheets/mobile/index.scss", :mobile

register_service_worker "service-worker/chat-service-worker-extensions.js"

register_svg_icon "comment-slash"
register_svg_icon "comment-dots"
register_svg_icon "lock"
register_svg_icon "strikethrough"
register_svg_icon "clipboard"
register_svg_icon "file-audio"
register_svg_icon "file-video"
register_svg_icon "file-image"
register_svg_icon "circle-stop"
register_svg_icon "filter"
register_svg_icon "filter-circle-xmark"
register_svg_icon "sort"
register_svg_icon "thumbtack-slash"

# route: /admin/plugins/chat
add_admin_route "chat.admin.title", "chat", use_new_show_route: true
use_horizontal_settings_form true

GlobalSetting.add_default(:allow_unsecure_chat_uploads, false)

module ::Chat
  PLUGIN_NAME = "chat"
  RETENTION_SETTINGS_TO_USER_OPTION_FIELDS = {
    chat_channel_retention_days: :dismissed_channel_retention_reminder,
    chat_dm_retention_days: :dismissed_dm_retention_reminder,
  }
  PRESENCE_REGEXP = %r{^/chat-reply/(\d+)(?:/thread/(\d+))?$}
end

require_relative "lib/chat/engine"
after_initialize do
  original_message_bus_group_ids_lookup = MessageBus.group_ids_lookup
  MessageBus.group_ids_lookup do |env|
    host = RailsMultisite::ConnectionManagement.host(env)
    RailsMultisite::ConnectionManagement.with_hostname(host) do
      Chat.message_bus_group_ids_for(original_message_bus_group_ids_lookup&.call(env))
    end
  end

  register_seedfu_fixtures(Rails.root.join("plugins/chat/db/fixtures"))

  UserNotifications.append_view_path(File.expand_path("../app/views", __FILE__))

  register_category_custom_field_type(Chat::HAS_CHAT_ENABLED, :boolean)

  register_search_index(
    enabled: -> { SiteSetting.chat_search_enabled },
    model_class: Chat::Message,
    search_data_class: Chat::MessageSearchData,
    index_version: 1,
    search_data:
      proc do |message, indexer_helper|
        {
          a_weight: message.message,
          d_weight: indexer_helper.scrub_html(message.cooked)[0..600_000],
        }
      end,
    load_unindexed_record_ids:
      proc do |limit:, index_version:|
        Chat::Message
          .joins("LEFT JOIN chat_message_search_data ON chat_message_id = chat_messages.id")
          .where(
            "chat_message_search_data.locale IS NULL OR chat_message_search_data.locale != ? OR chat_message_search_data.version != ?",
            SiteSetting.default_locale,
            index_version,
          )
          .order("chat_messages.id ASC")
          .limit(limit)
          .pluck(:id)
      end,
  )

  register_user_custom_field_type(Chat::LAST_CHAT_CHANNEL_ID, :integer)
  DiscoursePluginRegistry.serialized_current_user_fields << Chat::LAST_CHAT_CHANNEL_ID
  DiscoursePluginRegistry.register_flag_applies_to_type("Chat::Message", self)

  register_editable_user_option(:chat_enabled)
  register_editable_user_option(:chat_quick_reaction_type)
  register_editable_user_option(:chat_quick_reactions_custom)
  register_editable_user_option(:chat_sound)
  register_editable_user_option(:ignore_channel_wide_mention)
  register_editable_user_option(:show_thread_title_prompts)
  register_editable_user_option(:chat_announce_new_messages)
  register_editable_user_option(:chat_channel_list_filter)
  register_editable_user_option(:chat_channel_list_filter_starred)
  register_editable_user_option(:chat_channel_list_filter_dms)
  register_editable_user_option(:chat_channel_list_sort)
  register_editable_user_option(:chat_channel_list_sort_starred)
  register_editable_user_option(:chat_channel_list_sort_dms)
  register_editable_user_option(:chat_new_message_sound)
  register_editable_user_option(:chat_email_frequency)
  register_editable_user_option(:chat_header_indicator_preference)
  register_editable_user_option(:chat_separate_sidebar_mode)
  register_editable_user_option(:chat_send_shortcut)

  # When a user opts into chat-only push notifications, suppress every push that
  # isn't a chat message/mention. Registered here (rather than in core) so it's
  # only active while chat is enabled, and runs alongside core's other filters.
  register_push_notification_filter do |user, payload|
    if user.user_option.push_notification_level_chat_only? && user.user_option.chat_enabled
      payload[:notification_type].in?(::Notification.types.values_at(:chat_mention, :chat_message))
    else
      true
    end
  end

  register_reviewable_type Chat::ReviewableMessage

  if respond_to?(:register_discourse_workflows_node)
    register_discourse_workflows_node do
      [
        DiscourseWorkflows::Nodes::SendChatMessage::V1,
        DiscourseWorkflows::Nodes::ChatApproval::V1,
        DiscourseWorkflows::Nodes::ChatApproval::V2,
        DiscourseWorkflows::Nodes::ChatMessageCreated::V1,
      ]
    end

    on(:chat_message_interaction) do |interaction|
      next unless SiteSetting.enable_discourse_workflows

      action_id = interaction.action.is_a?(Hash) ? interaction.action["action_id"].to_s : ""
      next if action_id.blank?
      resume_request =
        DiscourseWorkflows::InteractiveResume.from_action_id(
          action_id,
          expected_node_type: "action:chat_approval",
          allowed_actions:
            DiscourseWorkflows::Nodes::ChatApproval::V1::ACTION_IDS +
              DiscourseWorkflows::Nodes::ChatApproval::V2::ACTION_IDS,
        )
      next if resume_request.blank?

      if DiscourseWorkflows::Nodes::ChatApproval::V1::ACTION_IDS.include?(resume_request.action)
        Jobs.enqueue(
          Jobs::Chat::ResumeWorkflowApproval,
          action_id: action_id,
          channel_id: interaction.message.chat_channel_id,
        )
      else
        next if interaction.id.blank?

        Jobs.enqueue(Jobs::Chat::ResumeWorkflowApprovalInteraction, interaction_id: interaction.id)
      end
    end
  end

  reloadable_patch do |plugin|
    Site.preloaded_category_custom_fields << Chat::HAS_CHAT_ENABLED

    Guardian.prepend Chat::GuardianExtensions
    UserNotifications.prepend Chat::UserNotificationsExtension
    Notifications::ConsolidationPlan.prepend Chat::NotificationConsolidationExtension
    UserOption.prepend Chat::UserOptionExtension
    Category.prepend Chat::CategoryExtension
    Reviewable.prepend Chat::ReviewableExtension
    Bookmark.prepend Chat::BookmarkExtension
    Upload.prepend Chat::UploadExtension
    User.prepend Chat::UserExtension
    Group.prepend Chat::GroupExtension
    Plugin::Instance.prepend Chat::PluginInstanceExtension
    Jobs::ExportCsvFile.prepend Chat::MessagesExporter
    WebHook.prepend Chat::OutgoingWebHookExtension
  end

  reloadable_patch do
    Oneboxer.register_local_handler("chat/chat") do |url, route|
      Chat::OneboxHandler.handle(url, route)
    end

    InlineOneboxer.register_local_handler("chat/chat") do |url, route|
      Chat::InlineOneboxHandler.handle(url, route)
    end
  end

  register_modifier(:onebox_previews) do |previews, urls, guardian, block|
    next previews if !Chat::MessageOneboxes.viewer_permissions? || !guardian.can_chat?

    links = urls.uniq.map { |url| { url:, block: } }
    previews.merge(Chat::MessageOneboxes.lookup(links, guardian).index_by { |onebox| onebox[:url] })
  end

  register_modifier(:cooked_onebox_placeholder) do |placeholder, url, element|
    placeholder || Chat::MessageOneboxes.placeholder(url, element)
  end

  register_upload_in_use do |upload|
    Chat::Message.where(
      "message LIKE ? OR message LIKE ?",
      "%#{upload.sha1}%",
      "%#{upload.base62_sha1}%",
    ).exists? ||
      Chat::Draft.where(
        "data LIKE ? OR data LIKE ?",
        "%#{upload.sha1}%",
        "%#{upload.base62_sha1}%",
      ).exists? || Chat::MessageHotlinkedMedia.where(upload_id: upload.id).exists?
  end

  add_to_serializer(:user_card, :can_chat_user) do
    return false if !SiteSetting.chat_enabled
    return false if scope.user.blank?
    return false if !scope.user.user_option.chat_enabled || !object.user_option.chat_enabled

    scope.can_direct_message? && Guardian.new(object).can_chat? &&
      scope.recipient_allows_direct_messages?(object)
  end

  add_to_serializer(:hidden_profile, :can_chat_user) do
    return false if !SiteSetting.chat_enabled
    return false if scope.user.blank?
    return false if !scope.user.user_option.chat_enabled || !object.user_option.chat_enabled

    scope.can_direct_message? && Guardian.new(object).can_chat? &&
      scope.recipient_allows_direct_messages?(object)
  end

  add_to_serializer(
    :current_user,
    :can_chat,
    include_condition: -> do
      return @can_chat if defined?(@can_chat)
      @can_chat = SiteSetting.chat_enabled && scope.can_chat?
    end,
  ) { true }

  add_to_serializer(:user, :can_chat, include_condition: -> { include_can_edit? && can_edit }) do
    object.guardian.can_chat?
  end

  add_to_serializer(
    :current_user,
    :can_direct_message,
    include_condition: -> do
      return @can_direct_message if defined?(@can_direct_message)
      @can_direct_message = include_has_chat_enabled? && scope.can_direct_message?
    end,
  ) { true }

  add_to_serializer(
    :current_user,
    :has_chat_enabled,
    include_condition: -> do
      return @has_chat_enabled if defined?(@has_chat_enabled)
      @has_chat_enabled = include_can_chat? && object.user_option.chat_enabled
    end,
  ) { true }

  add_to_serializer(
    :current_user,
    :chat_sound,
    include_condition: -> { include_has_chat_enabled? && object.user_option.chat_sound },
  ) { object.user_option.chat_sound }

  add_to_serializer(
    :current_user,
    :needs_channel_retention_reminder,
    include_condition: -> do
      include_has_chat_enabled? && object.staff? &&
        !object.user_option.dismissed_channel_retention_reminder &&
        !SiteSetting.chat_channel_retention_days.zero?
    end,
  ) { true }

  add_to_serializer(
    :current_user,
    :needs_dm_retention_reminder,
    include_condition: -> do
      include_has_chat_enabled? && !object.user_option.dismissed_dm_retention_reminder &&
        !SiteSetting.chat_dm_retention_days.zero?
    end,
  ) { true }

  add_to_serializer(
    :current_user,
    :managed_chat_category_ids,
    include_condition: -> { include_has_chat_enabled? && managed_chat_category_ids.present? },
  ) { @managed_chat_category_ids ||= scope.delegated_chat_channel_category_ids }

  add_to_serializer(:current_user, :has_joinable_public_channels) do
    Chat::ChannelFetcher.secured_public_channel_search(
      scope,
      following: false,
      limit: 1,
      status: :open,
    ).exists?
  end

  add_to_serializer(
    :current_user,
    :chat_drafts,
    include_condition: -> { include_has_chat_enabled? },
  ) do
    Chat::Draft
      .where(user_id: object.id)
      .order(updated_at: :desc)
      .limit(20)
      .pluck(:chat_channel_id, :data, :thread_id)
      .map { |row| { channel_id: row[0], data: row[1], thread_id: row[2] } }
  end

  add_to_serializer(
    :user_notification_total,
    :chat_notifications,
    include_condition: -> do
      return @has_chat_enabled if defined?(@has_chat_enabled)
      @has_chat_enabled =
        SiteSetting.chat_enabled && scope.can_chat? && object.user_option.chat_enabled
    end,
  ) { Chat::ChannelFetcher.unreads_total(scope) }

  add_to_serializer(:user_option, :chat_enabled) { object.chat_enabled }

  add_to_serializer(
    :user_option,
    :chat_sound,
    include_condition: -> { object.chat_sound.present? },
  ) { object.chat_sound }

  add_to_serializer(:user_option, :ignore_channel_wide_mention) do
    object.ignore_channel_wide_mention
  end

  add_to_serializer(:user_option, :show_thread_title_prompts) { object.show_thread_title_prompts }

  add_to_serializer(:current_user_option, :show_thread_title_prompts) do
    object.show_thread_title_prompts
  end

  add_to_serializer(:user_option, :chat_announce_new_messages) { object.chat_announce_new_messages }

  add_to_serializer(:user_option, :chat_channel_list_filter) { object.chat_channel_list_filter }

  add_to_serializer(:current_user_option, :chat_channel_list_filter) do
    object.chat_channel_list_filter
  end

  add_to_serializer(:user_option, :chat_channel_list_sort) { object.chat_channel_list_sort }

  add_to_serializer(:current_user_option, :chat_channel_list_sort) { object.chat_channel_list_sort }

  add_to_serializer(:user_option, :chat_channel_list_sort_starred) do
    object.chat_channel_list_sort_starred
  end

  add_to_serializer(:current_user_option, :chat_channel_list_sort_starred) do
    object.chat_channel_list_sort_starred
  end

  add_to_serializer(:user_option, :chat_channel_list_sort_dms) { object.chat_channel_list_sort_dms }

  add_to_serializer(:current_user_option, :chat_channel_list_sort_dms) do
    object.chat_channel_list_sort_dms
  end

  add_to_serializer(:user_option, :chat_channel_list_filter_starred) do
    object.chat_channel_list_filter_starred
  end

  add_to_serializer(:current_user_option, :chat_channel_list_filter_starred) do
    object.chat_channel_list_filter_starred
  end

  add_to_serializer(:user_option, :chat_channel_list_filter_dms) do
    object.chat_channel_list_filter_dms
  end

  add_to_serializer(:current_user_option, :chat_channel_list_filter_dms) do
    object.chat_channel_list_filter_dms
  end

  add_to_serializer(:current_user_option, :chat_announce_new_messages) do
    object.chat_announce_new_messages
  end

  add_to_serializer(:user_option, :chat_new_message_sound) { object.chat_new_message_sound }

  add_to_serializer(:current_user_option, :chat_new_message_sound) { object.chat_new_message_sound }

  add_to_serializer(:user_option, :chat_email_frequency) { object.chat_email_frequency }

  add_to_serializer(:user_option, :chat_header_indicator_preference) do
    object.chat_header_indicator_preference
  end

  add_to_serializer(:current_user_option, :chat_header_indicator_preference) do
    object.chat_header_indicator_preference
  end

  add_to_serializer(:user_option, :chat_separate_sidebar_mode) { object.chat_separate_sidebar_mode }

  add_to_serializer(:current_user_option, :chat_separate_sidebar_mode) do
    object.chat_separate_sidebar_mode
  end

  # TODO(2027-01): compatibility alias for cached JS bundles that still read
  # chat_send_shortcut; remove alongside the chat_send_shortcut column drop.
  add_to_serializer(:user_option, :chat_send_shortcut) { object.send_shortcut }

  add_to_serializer(:current_user_option, :chat_send_shortcut) { object.send_shortcut }

  add_to_serializer(:user_option, :chat_quick_reaction_type) { object.chat_quick_reaction_type }
  add_to_serializer(:current_user_option, :chat_quick_reaction_type) do
    object.chat_quick_reaction_type
  end

  add_to_serializer(:user_option, :chat_quick_reactions_custom) do
    object.chat_quick_reactions_custom
  end
  add_to_serializer(:current_user_option, :chat_quick_reactions_custom) do
    object.chat_quick_reactions_custom
  end

  add_to_serializer(
    :category,
    :has_chat_channels,
    include_condition: -> { SiteSetting.chat_enabled },
  ) { object.category_channels.exists? }

  register_site_categories_callback do |categories, guardian|
    next if guardian.is_staff? || !SiteSetting.chat_enabled || !guardian.can_chat?

    categories.each do |category|
      if guardian.can_create_delegated_chat_channel?(Category.new(id: category[:id]))
        category[:can_create_chat_channel] = true
      end
    end
  end

  add_to_serializer(
    :basic_category,
    :can_create_chat_channel,
    include_condition: -> { scope&.can_create_delegated_chat_channel?(object) },
  ) { true }

  on(:site_setting_changed) do |name, old_value, new_value|
    user_option_field = Chat::RETENTION_SETTINGS_TO_USER_OPTION_FIELDS[name.to_sym]
    begin
      if user_option_field && old_value != new_value && !new_value.zero?
        UserOption.where(user_option_field => true).update_all(user_option_field => false)
      end
    rescue => e
      Rails.logger.warn(
        "Error updating user_options fields after chat retention settings changed: #{e}",
      )
    end

    if name == :secure_uploads && old_value == false && new_value == true
      Chat::SecureUploadsCompatibility.update_settings
    end

    if name == :chat_allowed_groups
      Jobs.enqueue(Jobs::Chat::AutoJoinUsers, event: "chat_allowed_groups_changed")
    end
  end

  on(:post_alerter_after_save_post) do |post, new_record, notified|
    next if !new_record
    Chat::PostNotificationHandler.new(post, notified).handle
  end

  on(:group_destroyed) do |group, _user_ids|
    Chat::AutoLeaveChannels.call(params: { group_id: group.id, event: :group_destroyed })
  end

  homepage_channel = -> { Chat::Channel.find_by(id: SiteSetting.chat_homepage_channel.presence) }

  register_modifier(:design_wizard_homepages) do |options|
    next options if !SiteSetting.enable_public_channels

    channel = Chat::CategoryChannel.find_by(chatable_id: SiteSetting.general_category_id)
    next options if !channel || channel.archived? || channel.read_restricted?

    options +
      [
        {
          id: "chat",
          name: I18n.t("chat.design_wizard_homepage_name"),
          description: I18n.t("chat.design_wizard_homepage_description", channel: channel.title),
          icon: "comments",
          illustration: "conversation",
          path: channel.relative_url.delete_prefix(Discourse.base_path),
          settings: {
            chat_homepage_channel: channel.id.to_s,
          },
        },
      ]
  end

  register_homepage(
    "chat",
    name: "chat.homepage_option",
    path: -> { homepage_channel.call&.relative_url&.delete_prefix(Discourse.base_path) || "/chat" },
    route: "chat/chat#respond",
    anonymous: true,
    enabled: -> { SiteSetting.enable_public_channels },
    available: ->(guardian:, request:) do
      channel = homepage_channel.call
      next false if channel.nil? || channel.archived? || !channel.public_channel?
      next false if CrawlerDetection.crawler_layout_request?(request)

      if guardian.anonymous?
        guardian.can_preview_anonymous_public_chat_channel?(channel)
      else
        guardian.can_chat? && guardian.user.user_option&.chat_enabled &&
          guardian.can_preview_chat_channel?(channel)
      end
    end,
  )

  register_presence_channel_prefix("chat") do |channel_name|
    next if channel_name != "/chat/online"
    PresenceChannel::Config.new.tap { |config| config.allowed_group_ids = Chat.allowed_group_ids }
  end

  register_presence_channel_prefix("chat-reply") do |channel_name|
    channel_id, thread_id = Chat::PRESENCE_REGEXP.match(channel_name)&.captures

    next if channel_id.blank?

    chat_channel =
      if thread_id.present?
        Chat::Thread.find_by(id: thread_id, channel_id:)&.channel
      else
        Chat::Channel.find_by(id: channel_id)
      end

    next if chat_channel.nil?

    PresenceChannel::Config.new.tap do |config|
      config.allowed_user_ids = chat_channel.allowed_user_ids

      if chat_channel.category_channel? && chat_channel.read_restricted?
        config.allowed_group_ids = chat_channel.allowed_group_ids
        config.publish_group_ids =
          chat_channel.allowed_group_ids.map do |group_id|
            Chat.restricted_category_message_bus_audience_id(group_id)
          end
        config.required_group_ids = Chat.message_bus_allowed_group_ids
      elsif chat_channel.category_channel? && Chat.anonymous_public_channel_access_allowed?
        config.public = true
      elsif chat_channel.category_channel?
        config.allowed_group_ids = Chat.message_bus_allowed_group_ids
      end
    end
  end

  on(:user_seen) do |user|
    if user.last_seen_at == user.first_seen_at
      Chat::AutoJoinChannels.call(params: { user_id: user.id })
    end
  end

  on(:user_confirmed_email) do |user|
    Chat::AutoJoinChannels.call(params: { user_id: user.id }) if user.active?
  end

  on(:user_added_to_group) do |user, group|
    Chat::AutoJoinChannels.call(params: { user_id: user.id }) do |result|
      on_exceptions do |exception|
        Rails.logger.warn(
          "[chat] Error auto-joining user #{user.id} to channels after being added to group #{group.id}: #{exception.message}\n\n#{result.inspect_steps}",
        )
      end
    end
  end

  on(:user_removed_from_group) do |user, _group|
    Chat::AutoLeaveChannels.call(params: { user_id: user.id, event: :user_removed_from_group })
  end

  on(:category_updated) do |category|
    # There's a bug on core where this event is triggered with an `#update` result (true/false)
    next unless category.is_a?(Category)
    next unless category_channel = Chat::Channel.find_by(chatable: category)

    if category_channel.auto_join_users
      Chat::AutoJoinChannels.call(params: { category_id: category.id })
    end
    Chat::AutoLeaveChannels.call(params: { category_id: category.id, event: :category_updated })
  end

  # outgoing webhook events
  %i[
    chat_message_created
    chat_message_edited
    chat_message_trashed
    chat_message_restored
  ].each do |chat_message_event|
    on(chat_message_event) do |message, channel, user|
      guardian = Guardian.new(user)

      payload = {
        message: Chat::MessageSerializer.new(message, { scope: guardian, root: false }).as_json,
        channel:
          Chat::ChannelSerializer.new(
            channel,
            { scope: guardian, membership: channel.membership_for(user), root: false },
          ).as_json,
      }

      category_id = channel.chatable_type == "Category" ? channel.chatable_id : nil

      WebHook.enqueue_chat_message_hooks(
        chat_message_event,
        payload.to_json,
        category_id: category_id,
      )
    end
  end

  Discourse::Application.routes.append do
    mount ::Chat::Engine, at: "/chat"

    get "/admin/plugins/chat/hooks" => "chat/admin/incoming_webhooks#index",
        :constraints => StaffConstraint.new
    post "/admin/plugins/chat/hooks" => "chat/admin/incoming_webhooks#create",
         :constraints => StaffConstraint.new
    put "/admin/plugins/chat/hooks/:incoming_chat_webhook_id" =>
          "chat/admin/incoming_webhooks#update",
        :constraints => StaffConstraint.new
    get "/admin/plugins/chat/hooks/new" => "chat/admin/incoming_webhooks#new",
        :constraints => StaffConstraint.new
    get "/admin/plugins/chat/hooks/:incoming_chat_webhook_id/edit" =>
          "chat/admin/incoming_webhooks#edit",
        :constraints => StaffConstraint.new
    delete "/admin/plugins/chat/hooks/:incoming_chat_webhook_id" =>
             "chat/admin/incoming_webhooks#destroy",
           :constraints => StaffConstraint.new
    get "u/:username/preferences/chat" => "users#preferences",
        :constraints => {
          username: RouteFormat.username,
        }
  end

  add_automation_scriptable("send_chat_message") do
    field :chat_channel_id, component: :text, required: true
    field :message, component: :message, required: true, accepts_placeholders: true
    field :sender, component: :user

    placeholder :channel_name
    placeholder :post_quote, triggerable: :post_created_edited

    triggerables %i[recurring topic_tags_changed post_created_edited]

    script do |context, fields, automation|
      sender = utils.resolve_actor(fields["sender"])
      next unless sender
      channel = Chat::Channel.find_by(id: fields.dig("chat_channel_id", "value"))
      placeholders = { channel_name: channel.title(sender) }.merge(context["placeholders"] || {})

      if context["kind"] == "post_created_edited"
        placeholders[:post_quote] = utils.build_quote(context["post"])
      end

      creator =
        ::Chat::CreateMessage.call(
          guardian: sender.guardian,
          params: {
            chat_channel_id: channel.id,
            message: utils.apply_placeholders(fields.dig("message", "value"), placeholders),
          },
        )

      if creator.failure?
        Rails.logger.warn "[discourse-automation] Chat message failed to send:\n#{creator.inspect_steps}"
      end
    end
  end

  add_api_key_scope(
    :chat,
    {
      create_message: {
        actions: %w[chat/api/channel_messages#create],
        path_params: %i[chat_channel_id],
      },
    },
  )

  # Dark mode email styles
  reloadable_patch do
    Email::Styles.register_plugin_style do |fragment|
      fragment.css(".chat-summary-header").each { |element| element[:dm] = "header" }
      fragment.css(".chat-summary-content").each { |element| element[:dm] = "body" }
    end
  end

  register_email_unsubscribe_option("chat_summary", :chat_email_frequency)

  register_stat("chat_messages", expose_via_api: true) { Chat::Statistics.about_messages }
  register_stat("chat_users", expose_via_api: true) { Chat::Statistics.about_users }
  register_stat("chat_channels", expose_via_api: true) { Chat::Statistics.about_channels }

  register_stat("chat_channel_messages") { Chat::Statistics.channel_messages }
  register_stat("chat_direct_messages") { Chat::Statistics.direct_messages }
  register_stat("chat_open_channels_with_threads_enabled") do
    Chat::Statistics.open_channels_with_threads_enabled
  end
  register_stat("chat_threaded_messages") { Chat::Statistics.threaded_messages }

  # Make sure to update spec/system/hashtag_autocomplete_spec.rb when changing this.
  register_hashtag_data_source(Chat::ChannelHashtagDataSource)
  register_hashtag_content_store(Chat::MessageHashtagStore)
  register_hashtag_type_priority_for_context("channel", "chat-composer", 200)
  register_hashtag_type_priority_for_context("category", "chat-composer", 100)
  register_hashtag_type_priority_for_context("tag", "chat-composer", 50)
  register_hashtag_type_priority_for_context("channel", "topic-composer", 10)

  register_post_stripper do |nokogiri_fragment|
    # A descendant selector rescans every nested transcript's subtree. Carry
    # transcript state through a single walk instead.
    removals = []
    stack = nokogiri_fragment.element_children.map { |child| [child, false] }

    until stack.empty?
      node, in_transcript = stack.pop
      classes = node["class"].to_s.split

      if in_transcript && classes.include?("mention")
        removals << node
        next
      end

      below_transcript = in_transcript || classes.include?("chat-transcript")
      node.element_children.each { |child| stack << [child, below_transcript] }
    end

    removals.each(&:remove)
  end

  reloadable_patch do
    Site.markdown_additional_options["chat"] = {
      limited_pretty_text_features:
        Chat::Message::MARKDOWN_FEATURES +
          DiscoursePluginRegistry.chat_markdown_features.map(&:to_s),
      limited_pretty_text_markdown_rules: Chat::Message::MARKDOWN_IT_RULES,
      onebox_limit: PrettyText::NO_ONEBOX_LIMIT,
      hashtag_configurations: HashtagAutocompleteService.contexts_with_ordered_types,
    }
  end

  register_user_destroyer_on_content_deletion_callback(
    Proc.new { |user| Jobs.enqueue(Jobs::Chat::DeleteUserMessages, user_id: user.id) },
  )

  register_notification_consolidation_plan(
    Chat::NotificationConsolidationExtension.watched_thread_message_plan,
  )

  register_bookmarkable(Chat::MessageBookmarkable)

  register_notification_visibility_rule(
    types: %i[chat_mention chat_invitation chat_watched_thread],
  ) do |guardian|
    channel_id = Notification::Feed.data_id("chat_channel_id")
    channel =
      Chat::ChannelFetcher.allowed_channels(guardian).where("chat_channels.id = #{channel_id}")

    Notification::Feed.exists(channel)
  end

  register_notification_visibility_rule(types: %i[chat_watched_thread]) do |guardian|
    thread_id = Notification::Feed.data_id("chat_thread_id")
    original_messages =
      Chat::Message.unscoped.where(
        "chat_messages.id = (SELECT original_message_id FROM chat_threads WHERE id = #{thread_id})",
      )

    if !guardian.is_staff?
      moderated_channels =
        Chat::Channel.where(
          chatable_type: Category.polymorphic_name,
          chatable_id: guardian.moderated_category_ids.to_a,
        )
      original_messages =
        original_messages.where(deleted_at: nil).or(
          original_messages.where(chat_channel_id: moderated_channels.select(:id)),
        )
    end

    Notification::Feed.exists(original_messages)
  end

  # When we eventually allow secure_uploads in chat, this will need to be
  # removed. Depending on the channel, uploads may end up being secure.
  reloadable_patch { UploadSecurity.register_custom_public_type("chat-composer") }

  if Rails.env.local?
    DiscoursePluginRegistry.discourse_dev_populate_reviewable_types.add DiscourseDev::ReviewableMessage
  end

  register_first_admin_bootstrap do |user|
    # Don't want to greet new admins with the ugly channel retention reminder
    user.user_option.update!(dismissed_channel_retention_reminder: true)
  end
end

after_initialize do
  require_relative "lib/chat/mcp_tools"

  register_mcp_tool(
    "chat_channel_list",
    title: "List chat channels",
    description:
      "Lists chat channels followed by the authenticated user, including direct-message channels.",
    implementation: Chat::McpTools::ListChannels,
    input_schema: Chat::McpTools::ListChannels::INPUT_SCHEMA,
    output_schema: Chat::McpTools::ListChannels::OUTPUT_SCHEMA,
    required_scopes: Chat::McpTools::ListChannels::REQUIRED_SCOPES,
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
    },
    availability: -> { SiteSetting.chat_enabled },
  )
  register_mcp_tool(
    "discourse_get_chat_messages",
    title: "Get chat messages",
    description: "Reads a bounded page of messages from a visible chat channel.",
    implementation: Chat::McpTools::ListMessages,
    input_schema: Chat::McpTools::ListMessages::INPUT_SCHEMA,
    output_schema: Chat::McpTools::ListMessages::OUTPUT_SCHEMA,
    required_scopes: Chat::McpTools::ListMessages::REQUIRED_SCOPES,
    annotations: {
      readOnlyHint: true,
      destructiveHint: false,
    },
    availability: -> { SiteSetting.chat_enabled },
  )
  register_mcp_tool(
    "chat_message_create",
    title: "Create chat message",
    description: "Creates a message in a chat channel as the authenticated user.",
    implementation: Chat::McpTools::CreateMessage,
    input_schema: Chat::McpTools::CreateMessage::INPUT_SCHEMA,
    output_schema: Chat::McpTools::CreateMessage::OUTPUT_SCHEMA,
    required_scopes: Chat::McpTools::CreateMessage::REQUIRED_SCOPES,
    annotations: {
      readOnlyHint: false,
      destructiveHint: false,
    },
    risk: :write,
    availability: -> { SiteSetting.chat_enabled },
  )

  if defined?(DiscourseAi)
    require_relative "lib/chat/agent_tools"
    DiscourseAi.register_tools(
      [Chat::AgentTools::ListChatChannels, Chat::AgentTools::GetChatMessages],
      plugin: self,
    )
  end
end
