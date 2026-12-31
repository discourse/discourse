# frozen_string_literal: true

module SuggestedEdits
  class Engine < ::Rails::Engine
    engine_name SuggestedEdits::PLUGIN_NAME
    isolate_namespace SuggestedEdits
    config.autoload_paths << File.join(config.root, "lib")
  end
end
