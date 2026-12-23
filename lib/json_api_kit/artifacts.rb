# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    Error = Class.new(JsonApiKit::Error)

    class << self
      def registry(owners: Owner.all)
        Registry.new.tap do |registry|
          registry.register(:warp_drive) do
            WarpDrive::Generator.new(owners:, resources: Resources.discover(owners:))
          end
        end
      end

      def check(registry: self.registry, root: Rails.root)
        prepare(registry:, root:) { |changes, _| changes }
      end

      def generate(registry: self.registry, root: Rails.root)
        prepare(registry:, root:) do |changes, workspace|
          workspace.apply(changes)
          changes
        end
      end

      private

      def prepare(registry:, root:)
        plan = registry.plan
        workspace = Workspace.new(owned_directories: plan.owned_directories, root:)
        yield Changes.new(expected: plan.files, actual: workspace.read), workspace
      end
    end
  end
end
