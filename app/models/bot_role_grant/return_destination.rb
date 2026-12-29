# frozen_string_literal: true

class BotRoleGrant::ReturnDestination
  def self.resolve(bot, guardian, name, resource_id)
    registered_path(bot, guardian, name, resource_id) || bot_path(bot)
  end

  def self.registered_path(bot, guardian, name, resource_id)
    entry =
      DiscoursePluginRegistry.bot_role_return_destinations.find do |destination|
        destination.first == name
      end
    return if !entry || !resource_id.to_s.match?(/\A[1-9]\d{0,17}\z/)

    path = entry.last.call(guardian, bot, resource_id.to_i)
    if path.is_a?(String) && path.start_with?("#{Discourse.base_path}/") &&
         !path.start_with?("//") && !path.include?("\\")
      path
    end
  end

  def self.bot_path(bot)
    Rails.application.routes.url_helpers.admin_user_show_path(
      id: bot.id,
      username: bot.username,
      script_name: Discourse.base_path,
    )
  end
end
