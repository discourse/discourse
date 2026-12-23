# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class Destination
      CORE_OUTPUT_DIR = Pathname("frontend/discourse/app/data/schemas/json-api")
      PLUGIN_OUTPUT_SUBDIR = Pathname("assets/javascripts/discourse/data/schemas/json-api")
      private_constant :CORE_OUTPUT_DIR, :PLUGIN_OUTPUT_SUBDIR

      def self.for(owner, core_root:)
        owner.core? ? Core.new : Plugin.new(owner, core_root:)
      end

      def local_import(target) = "./#{target.filename}"

      def output_path(target) = output_dir.join(target.filename)

      class Core < Destination
        def output_dir = CORE_OUTPUT_DIR

        def helpers_import = "../helpers.ts"

        def external_target?(_target) = false

        def record_import(target) = local_import(target)
      end

      class Plugin < Destination
        attr_reader :output_dir

        def initialize(owner, core_root:)
          @output_dir = owner.root.relative_path_from(core_root).join(PLUGIN_OUTPUT_SUBDIR)
        end

        def helpers_import = "discourse/data/schemas/helpers"

        def external_target?(target) = target.owner.core?

        def record_import(target)
          return "discourse/data/schemas/json-api/#{target.file_stem}" if external_target?(target)

          local_import(target)
        end
      end
    end
  end
end
