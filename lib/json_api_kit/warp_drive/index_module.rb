# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class IndexModule
      FILENAME = "index.ts"

      def initialize(destination:, modules:)
        @destination = destination
        @ordered_modules = modules.sort_by(&:file_stem)
      end

      def filename = FILENAME

      def output_path = destination.output_path(self)

      def render
        [HEADER, imports_block, exports_block, schema_list_line].join("\n\n") + "\n"
      end

      private

      attr_reader :destination, :ordered_modules

      delegate :helpers_import, :local_import, to: :destination, private: true

      def imports_block
        [helper_import_line, *ordered_modules.map { schema_import_line(it) }].join("\n")
      end

      def exports_block = ordered_modules.flat_map { export_lines(it) }.join("\n")

      def schema_list_line
        schemas = ordered_modules.map(&:schema_name).join(", ")
        "export const jsonApiSchemas: LegacyResourceSchema[] = [#{schemas}];"
      end

      def helper_import_line = "import type { LegacyResourceSchema } from \"#{helpers_import}\";"

      def schema_import_line(mod) = "import { #{mod.schema_name} } from \"#{local_import(mod)}\";"

      def export_lines(mod)
        path = local_import(mod)
        [
          "export { #{mod.schema_name} } from \"#{path}\";",
          "export type { #{mod.record_name} } from \"#{path}\";",
        ]
      end
    end
  end
end
