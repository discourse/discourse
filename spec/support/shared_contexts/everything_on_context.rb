# frozen_string_literal: true

# The "everything on" admin: every bundled plugin enabled and every non-conceptual boolean
# upcoming change on. Auth plugins get stub credentials so their enable setting validates.
# Returns the settings that still refuse the value so a spec can report them.
# CI's plugin jobs also clone official plugins that core doesn't ship; they're left alone.
module EverythingOnHelper
  BUNDLED_PLUGIN_DIRS =
    `git -C #{Rails.root} ls-tree --name-only -d HEAD plugins/`.split.map { File.basename(it) }

  def bundled_plugins
    Discourse.plugins.select { |plugin| BUNDLED_PLUGIN_DIRS.include?(plugin.directory_name) }
  end

  def enable_everything
    Discourse.authenticators.each do |authenticator|
      authenticator.missing_settings.each { |name| try_set(name, "stub-#{name}") }
    end

    plugin_settings = bundled_plugins.filter_map(&:enabled_site_setting).uniq
    upcoming_changes =
      SiteSetting.upcoming_change_site_settings.select do |name|
        UpcomingChanges.change_status(name).to_s != "conceptual" &&
          SiteSetting.type_supervisor.get_type(name) == :bool
      end

    (plugin_settings + upcoming_changes).reject { |name| try_set(name, true) }
  end

  private

  def try_set(name, value)
    return false if !SiteSetting.respond_to?(name)
    SiteSetting.public_send("#{name}=", value)
    true
  rescue StandardError
    false
  end
end

RSpec.shared_context "with everything on" do
  include EverythingOnHelper

  before { enable_everything }
end
