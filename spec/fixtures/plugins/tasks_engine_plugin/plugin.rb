# frozen_string_literal: true

# name: tasks-engine-plugin
# about: a plugin whose Rails engine loads its rake tasks
# version: 0.1
# authors: Discourse

module ::TasksEnginePlugin
  class Engine < ::Rails::Engine
    engine_name "tasks_engine_plugin"
    isolate_namespace TasksEnginePlugin
  end
end
