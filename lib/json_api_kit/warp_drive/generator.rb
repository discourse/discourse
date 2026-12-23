# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class Generator
      def initialize(owners:, resources:, edition: nil, formatter: PrettierFormatter.new)
        @owners = owners
        @resources = resources
        @core_root = resolve_core_root
        @edition = edition || FrontendVersion.new(core_root:).edition
        @formatter = formatter
      end

      def owned_directories = destinations.values.map(&:output_dir)

      def files = formatter.format(output_modules.to_h { [it.output_path, it.render] })

      private

      attr_reader :owners, :resources, :edition, :formatter, :core_root

      def resolve_core_root
        core = owners.detect(&:core?)
        raise Error, "WarpDrive generator requires a core owner." unless core

        core.root
      end

      def destinations
        @destinations ||= owners.to_h { [it, Destination.for(it, core_root:)] }
      end

      def graph
        @graph ||=
          ResourceGraph.new(
            resources.map do |entry|
              ResourceModule.new(entry, edition:, destination: destinations.fetch(entry.owner))
            end,
          )
      end

      def output_modules = graph.linked_modules + index_modules

      def index_modules
        graph.linked_by_owner.map do |owner, linked_modules|
          IndexModule.new(destination: destinations.fetch(owner), modules: linked_modules)
        end
      end
    end
  end
end
