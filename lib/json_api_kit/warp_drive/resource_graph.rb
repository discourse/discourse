# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class ResourceGraph
      attr_reader :linked_modules

      def initialize(modules)
        @modules = modules
        @by_resource = modules.index_by(&:resource)
        verify_structure!
        @linked_modules = build_linked_modules
      end

      def linked_by_owner = linked_modules.group_by(&:owner)

      private

      attr_reader :modules, :by_resource

      def verify_structure!
        verify_unique!(modules, :wire_type)
        verify_owner_exports!
        modules.each(&:verify_fields!)
      end

      def build_linked_modules
        modules.map { LinkedModule.new(it, relationships: resolve_relationships(it)) }
      end

      def resolve_relationships(source)
        source.relationships.map do |member|
          target = resolve_target!(source, member)
          verify_relationship_boundary!(source, target, member)
          Relationship.for(member:, target:)
        end
      end

      def verify_owner_exports!
        modules
          .group_by(&:owner)
          .each_value do |owner_modules|
            verify_non_reserved_filenames!(owner_modules)
            %i[filename schema_name record_name].each { verify_unique!(owner_modules, it) }
          end
      end

      def verify_non_reserved_filenames!(owner_modules)
        conflict = owner_modules.detect { it.filename == IndexModule::FILENAME }
        return unless conflict

        raise InvalidResourceGraph,
              "#{conflict.resource} resolves to reserved filename #{IndexModule::FILENAME}."
      end

      def verify_unique!(group_modules, attr)
        value, group = group_modules.group_by(&attr).detect { |_, matching| matching.size > 1 }
        return unless group

        names = group.map(&:resource).join(", ")
        raise InvalidResourceGraph, "Duplicate #{attr} #{value.inspect} across resources: #{names}."
      end

      def resolve_target!(source, member)
        target_resource = member.declaration.resource
        by_resource[target_resource] or
          raise InvalidResourceGraph,
                "#{source.resource} relationship #{member.name.inspect} targets undiscovered resource #{target_resource}."
      end

      def verify_relationship_boundary!(source, target, member)
        return if source.owner.can_reference?(target.owner)

        if source.owner.core?
          raise InvalidResourceGraph,
                "Core resource #{source.resource} cannot relate to plugin resource #{target.resource} via #{member.name.inspect}."
        end

        raise InvalidResourceGraph,
              "Plugin resource #{source.resource} (#{source.owner.name}) cannot relate to plugin resource #{target.resource} (#{target.owner.name})."
      end
    end
  end
end
