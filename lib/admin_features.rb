# frozen_string_literal: true

# Spike: the admin navigation's map. Core's sections, feature groups and
# features are in config/admin_features.yml; each plugin adds its own in its
# config/admin_features.yml, in the same shape (Plugin::Instance#admin_features).
module AdminFeatures
  CORE_FILE = Rails.root.join("config/admin_features.yml")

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
      .slice(:sections, :groups, :sidebar, :hidden, :card_toggles, :features)
      .deep_transform_keys { _1.to_s.camelize(:lower) }
      .merge("redirects" => AdminRedirects.core_entries)
  end
end
