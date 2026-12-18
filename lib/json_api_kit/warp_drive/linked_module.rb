# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class LinkedModule
      BASE_HELPER_IMPORTS = [
        HelperImport.type("JsonApiRecord"),
        HelperImport.type("LegacyResourceSchema"),
        HelperImport.type("Type"),
        HelperImport.runtime("withDefaults"),
      ].freeze
      private_constant :BASE_HELPER_IMPORTS

      delegate :owner,
               :file_stem,
               :filename,
               :output_path,
               :schema_name,
               :record_name,
               to: :resource_module

      def initialize(resource_module, relationships:)
        @resource_module = resource_module
        @relationships = relationships
        verify_identifiers!
      end

      def render
        [HEADER, imports_block, record_block, schema_block].join("\n\n") + "\n"
      end

      private

      attr_reader :resource_module, :relationships

      delegate :resource, :destination, :wire_type, to: :resource_module, private: true
      delegate :helpers_import, :external_target?, :record_import, to: :destination, private: true

      def attributes
        @attributes ||= resource_module.attributes.map { Attribute.for(member: it, resource:) }
      end

      def fields = attributes + relationships

      def imported_targets
        @imported_targets ||= relationships.map(&:target).uniq.reject { it == resource_module }
      end

      def helper_imports
        @helper_imports ||= [
          (HelperImport.runtime("attrs") if attributes.any?),
          *fields.flat_map(&:helper_imports),
          *BASE_HELPER_IMPORTS,
        ].compact.uniq.sort_by(&:sort_key)
      end

      def verify_identifiers!
        identifiers =
          helper_imports.map(&:name) + [record_name, schema_name] +
            imported_targets.map(&:record_name)
        duplicate = identifiers.tally.detect { |_, count| count > 1 }&.first
        return unless duplicate

        raise InvalidResourceGraph,
              "#{resource} collides on TypeScript identifier #{duplicate.inspect}."
      end

      def imports_block = [helper_import_line, *target_import_lines].join("\n")

      def helper_import_line = "import { #{helper_imports.join(", ")} } from \"#{helpers_import}\";"

      def target_import_lines
        external, local = imported_targets.partition { external_target?(it) }

        (external.sort_by(&:file_stem) + local.sort_by(&:file_stem)).map do |target|
          "import type { #{target.record_name} } from \"#{record_import(target)}\";"
        end
      end

      def record_block
        [
          "export type #{record_name} = JsonApiRecord<{",
          "  readonly [Type]: \"#{wire_type}\";",
          *fields.map { "  #{it.record_property}" },
          "}>;",
        ].join("\n")
      end

      def schema_block
        <<~TS.chomp
          export const #{schema_name}: LegacyResourceSchema = withDefaults({
            type: "#{wire_type}",
            fields: #{fields_expression},
          });
        TS
      end

      def fields_expression
        return "[]" if fields.empty?
        return attrs_call if relationships.empty?

        "[\n    #{schema_fields.join(",\n    ")},\n  ]"
      end

      def schema_fields
        [("...#{attrs_call}" if attributes.any?), *relationships.map(&:schema_field)].compact
      end

      def attrs_call = "attrs(#{attributes.map { "\"#{it.name}\"" }.join(", ")})"
    end
  end
end
