# frozen_string_literal: true

# The admin navigation's map. Core's sections, feature groups and features are
# in config/admin_features.yml; each plugin declares its features, tabs,
# redirects and `settings_tab` in its own config/admin_features.yml
# (Plugin::Instance#admin_features), in the same shape.
module AdminFeatures
  CORE_FILE = Rails.root.join("config/admin_features.yml")

  def self.load(file)
    File.exist?(file) ? YAML.safe_load_file(file, symbolize_names: true) : {}
  end

  def self.core
    @core = nil if Rails.env.development?
    @core ||= load(CORE_FILE)
  end
end
