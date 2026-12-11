# frozen_string_literal: true

module Chat
  RESTRICTED_CATEGORY_ADMIN_AUDIENCE = "chat-restricted-category-v4-implicit-admin"

  HAS_CHAT_ENABLED = "has_chat_enabled"
  LAST_CHAT_CHANNEL_ID = "last_chat_channel_id"

  ONEBOX_TEMPLATE_PATH = Rails.root.join("plugins/chat/lib/onebox/templates")
  MESSAGE_ONEBOX_TEMPLATE_PATH = ONEBOX_TEMPLATE_PATH.join("discourse_chat_message.mustache")
  CHANNEL_ONEBOX_TEMPLATE_PATH = ONEBOX_TEMPLATE_PATH.join("discourse_chat_channel.mustache")
  THREAD_ONEBOX_TEMPLATE_PATH = ONEBOX_TEMPLATE_PATH.join("discourse_chat_thread.mustache")
  private_constant :ONEBOX_TEMPLATE_PATH,
                   :MESSAGE_ONEBOX_TEMPLATE_PATH,
                   :CHANNEL_ONEBOX_TEMPLATE_PATH,
                   :THREAD_ONEBOX_TEMPLATE_PATH

  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace Chat
    config.autoload_paths << File.join(config.root, "lib")
    scheduled_job_dir = "#{config.root}/app/jobs/scheduled"
    config.to_prepare do
      Rails.autoloaders.main.eager_load_dir(scheduled_job_dir) if Dir.exist?(scheduled_job_dir)
    end
  end

  def self.allowed_group_ids
    SiteSetting.chat_allowed_groups_map
  end

  def self.anonymous_public_channel_access_allowed?
    SiteSetting.enable_public_channels &&
      allowed_group_ids.include?(Group::AUTO_GROUPS[:anonymous_users])
  end

  def self.message_bus_group_ids_for(group_ids, user: nil)
    return group_ids if group_ids.blank? || !SiteSetting.chat_enabled

    chat_group_ids = group_ids
    if user&.admin? && SiteSetting.suppress_secured_categories_from_admin
      chat_group_ids = user.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]]
      if !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        chat_group_ids |= [Group::AUTO_GROUPS[:everyone]]
      end
    end
    return group_ids if (chat_group_ids & message_bus_allowed_group_ids).blank?

    audiences =
      chat_group_ids.map { |group_id| restricted_category_message_bus_audience_id(group_id) }
    if chat_group_ids.include?(Group::AUTO_GROUPS[:staff])
      audiences +=
        chat_group_ids.map do |group_id|
          restricted_category_message_bus_audience_id(group_id, staff: true)
        end
    end
    if user&.admin? && SiteSetting.suppress_secured_categories_from_admin
      audiences +=
        chat_group_ids.map do |group_id|
          restricted_category_message_bus_audience_id(group_id, readonly_admin: true)
        end
    end
    if user&.admin? && !SiteSetting.suppress_secured_categories_from_admin
      audiences << RESTRICTED_CATEGORY_ADMIN_AUDIENCE
    end
    group_ids + audiences
  end

  def self.restricted_category_message_bus_audience_id(
    group_id,
    readonly_admin: false,
    staff: false
  )
    scope = readonly_admin ? "readonly-admin-group" : "group"
    scope = "staff-#{scope}" if staff
    "chat-restricted-category-v4-#{scope}-#{group_id}"
  end

  def self.message_bus_allowed_group_ids
    pseudo_everyone_ids = [Group::AUTO_GROUPS[:everyone], Group::AUTO_GROUPS[:logged_in_users]]

    allowed_group_ids
      .reject { |group_id| group_id == Group::AUTO_GROUPS[:anonymous_users] }
      .map do |group_id|
        pseudo_everyone_ids.include?(group_id) ? Group::AUTO_GROUPS[:trust_level_0] : group_id
      end
      .uniq
  end

  def self.message_onebox_template
    return File.read(MESSAGE_ONEBOX_TEMPLATE_PATH) if Rails.env.development?

    @message_onebox_template ||= File.read(MESSAGE_ONEBOX_TEMPLATE_PATH)
  end

  def self.channel_onebox_template
    return File.read(CHANNEL_ONEBOX_TEMPLATE_PATH) if Rails.env.development?

    @channel_onebox_template ||= File.read(CHANNEL_ONEBOX_TEMPLATE_PATH)
  end

  def self.thread_onebox_template
    return File.read(THREAD_ONEBOX_TEMPLATE_PATH) if Rails.env.development?

    @thread_onebox_template ||= File.read(THREAD_ONEBOX_TEMPLATE_PATH)
  end
end
