# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    Owner =
      Data.define(:name, :root, :core) do
        class << self
          def core(root: Rails.root) = new(name: "core", root:, core: true)

          def for_plugin(plugin)
            new(name: plugin.directory_name, root: plugin.directory, core: false)
          end

          def all(root: Rails.root, plugins: Discourse.plugins)
            [core(root:), *plugins.sort_by(&:directory_name).map { for_plugin(it) }]
          end
        end

        def initialize(name:, root:, core:)
          super(name: name.to_s, root: Pathname(root), core:)
        end

        def core? = core

        def can_reference?(other) = other.core? || other == self

        def resources_dir = root.join("app/resources")
      end
  end
end
