# frozen_string_literal: true

# name: discourse-chat-integration
# about: Allows integration with several external chat system providers
# meta_topic_id: 66522
# version: 0.1
# author: David Taylor
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-chat-integration

enabled_site_setting :chat_integration_enabled

register_asset "stylesheets/chat-integration.scss"

register_svg_icon "rocket"
register_svg_icon "arrow-circle-o-right"
register_svg_icon "paper-plane"

module ::DiscourseChatIntegration
  PLUGIN_NAME = "discourse-chat-integration"
end

# Site setting validators must be loaded before initialize
require_relative "lib/discourse_chat_integration/provider/slack/slack_enabled_setting_validator"
require_relative "lib/discourse_chat_integration/provider/telegram/telegram_api_base_url_setting_validator"
require_relative "lib/discourse_chat_integration/chat_integration_reference_post"

after_initialize do
  require_relative "app/initializers/discourse_chat_integration"

  reloadable_patch do
    %w[
      app/jobs/regular/notify_chats
      app/jobs/onceoff/add_type_field
      app/jobs/onceoff/migrate_from_slack_official
      app/services/problem_check/channel_errors
      app/services/problem_check/telegram_webhook_secret_missing
    ].each do |file|
      load "#{__dir__}/#{file}.rb" # rubocop:disable Discourse/Plugins/UseRequireRelative
    end
  end

  register_topic_custom_field_type(
    DiscourseChatIntegration::Provider::SlackProvider::THREAD_LEGACY,
    :string,
  )

  register_problem_check ProblemCheck::ChannelErrors
  register_problem_check ProblemCheck::TelegramWebhookSecretMissing

  on(:site_setting_changed) do |name|
    next if name != :chat_integration_telegram_access_token

    SiteSetting.chat_integration_telegram_secret = ""
  end

  on_enabled_change do |_old_value, new_value|
    SiteSetting.chat_integration_telegram_secret = "" if !new_value
  end

  on(:post_created) do |post|
    # This will run for every post, even PMs. Don't worry, they're filtered out later.
    Jobs.enqueue_in(
      SiteSetting.chat_integration_delay_seconds.seconds,
      :notify_chats,
      post_id: post.id,
    )
  end

  add_admin_route "chat_integration.menu_title",
                  "discourse-chat-integration",
                  use_new_show_route: true

  if respond_to?(:register_discourse_workflows_node)
    register_discourse_workflows_node do
      [DiscourseWorkflows::Nodes::SendChatIntegrationMessage::V1]
    end
  end

  DiscourseChatIntegration::Provider.mount_engines

  if defined?(DiscourseAutomation)
    add_automation_scriptable("send_slack_message") do
      field :message, component: :message, required: true, accepts_placeholders: true
      field :url, component: :text, required: true
      field :channel, component: :text, required: true

      version 1

      triggerables %i[point_in_time recurring topic_tags_changed]

      script do |context, fields, automation|
        channel_name = fields.dig("channel", "value")
        channel =
          DiscourseChatIntegration::Channel.new(
            provider: "slack",
            data: {
              identifier: "##{channel_name}",
            },
          )

        begin
          if context["kind"] == DiscourseAutomation::Triggers::TOPIC_TAGS_CHANGED
            tag_changes = DiscourseChatIntegration::Provider.visible_tag_changes(context)
            next if tag_changes.values.all?(&:empty?)
            context = context.merge(tag_changes)
          end

          message =
            DiscourseChatIntegration::Provider::SlackProvider.create_slack_message(
              context: context,
              content: fields.dig("message", "value"),
              url: fields.dig("url", "value"),
              channel_name: channel_name,
            )
          DiscourseChatIntegration::Provider::SlackProvider.send_via_api(nil, channel, message)
        rescue StandardError => _
          # StandardError here is when there are no tags but content includes reference to them.
        end
      end
    end

    add_automation_scriptable("send_chat_integration_message") do
      field :provider,
            component: :choices,
            extra: {
              content:
                DiscourseChatIntegration::Provider.enabled_provider_names.map do |provider|
                  { id: provider, name: "chat_integration.provider.#{provider}.title" }
                end,
            },
            required: true
      field :channel_name, component: :text, required: true

      version 1

      triggerables %i[topic_tags_changed]

      script do |context, fields, automation|
        # DiscourseTagging.tag_topic_by_names runs on topic creation and on tags change
        # we only want to send a message when tags change
        next if context["topic"].new_record?

        tag_changes = DiscourseChatIntegration::Provider.visible_tag_changes(context)
        next if tag_changes.values.all?(&:empty?)

        provider = fields.dig("provider", "value")
        channel_name = fields.dig("channel_name", "value")

        post =
          DiscourseChatIntegration::ChatIntegrationReferencePost.new(
            user: context["user"],
            topic: context["topic"],
            kind: context["kind"],
            context: tag_changes,
          )
        provider = DiscourseChatIntegration::Provider.get_by_name(provider)

        channel = provider.get_channel_by_name(channel_name)

        if channel.nil?
          Rails.logger.warn "[discourse-automation] Channel not found. Automation ID: #{automation.id}"
          next
        end

        begin
          provider.trigger_notification(post, channel, nil)
        rescue StandardError => e
          Rails.logger.warn "[discourse-automation] Error while sending chat integration message. Automation ID: #{automation.id}"
          Rails.logger.warn "[discourse-chat-integration] Error: #{e.inspect}"
          Rails.logger.warn "[discourse-chat-integration] Channel: #{channel_name}"
          Rails.logger.warn "[discourse-chat-integration] Reference post: #{post.inspect}"
        end
      end
    end
  end
end
