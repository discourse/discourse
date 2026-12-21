# frozen_string_literal: true

# The admin navigation's map. Each plugin declares its features, tabs,
# redirects and `settings_tab` in its config/admin_features.yml
# (Plugin::Instance#admin_features).
module AdminFeatures
  def self.load(file)
    File.exist?(file) ? YAML.safe_load_file(file, symbolize_names: true) : {}
  end
end
