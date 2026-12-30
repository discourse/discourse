# frozen_string_literal: true

# Spike: the admin navigation's map. Core's sections, feature groups and
# features are in config/admin_features.yml; each plugin adds its own in its
# config/admin_features.yml, in the same shape (Plugin::Instance#admin_features).
module AdminFeatures
  CORE_FILE = Rails.root.join("config/admin_features.yml")

  def self.icon_for_page(i18n_key)
    plugins = Discourse.visible_plugins.map(&:name)
    icons = (@page_icons ||= {})[plugins] ||= build_page_icons
    icons[i18n_key]
  end

  def self.build_page_icons
    scope = "admin.new_navigation.registry"
    registry = AdminFeatureData.as_json.fetch("adminIa")
    icons = registry["pages"].to_h { |page| [page["nameKey"], page["icon"]] }
    registry["sections"].each do |section|
      icons["#{scope}.sections.#{section["id"].tr("-", "_")}.name"] = section["icon"]
    end
    registry["features"].each do |feature|
      item = feature["item"]
      next if item["shortcut"]
      id = item["id"].tr("-", "_")
      icons["#{scope}.items.#{id}.name"] = item["icon"]
      feature["tabs"]&.each do |tab|
        icons["#{scope}.tabs.#{id}.#{tab["id"].tr("-", "_")}.name"] = item["icon"]
      end
    end
    icons.freeze
  end
  private_class_method :build_page_icons

  def self.load(file)
    File.exist?(file) ? YAML.safe_load_file(file, symbolize_names: true) : {}
  end

  def self.core
    @core = nil if Rails.env.development?
    @core ||= load(CORE_FILE)
  end

  # Core's map as the admin client reads it, with core's redirects
  # (config/admin_redirects.yml, keys as declared) for links to old URLs the
  # app follows in place.
  def self.core_json
    core
      .slice(:pages, :sections, :groups, :sidebar, :hidden, :features)
      .deep_transform_keys { _1.to_s.camelize(:lower) }
      .merge("redirects" => AdminRedirects.core_entries)
  end
end
