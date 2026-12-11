# frozen_string_literal: true

module JsonApiKit
  class Resource
    class Surface
      UnsupportedEdition = Class.new(StandardError)
      Member = Data.define(:declaration, :name)
      Include = Data.define(:path, :resources) { def target = resources.last }
      private_constant :Include

      delegate :addressable?, :page_limits, to: :resource

      def initialize(resource, edition: Edition.current)
        @resource = resource
        @edition = edition
        verify_edition!
      end

      def type = glossary.member_type(resource.type)

      def attributes
        resource.attribute_declarations.map do |declaration|
          Member.new(declaration:, name: member_name(Name::Field, declaration.name))
        end
      end

      def relationships
        resource.relationships.map do |declaration|
          Member.new(declaration:, name: member_name(Name::Relationship, declaration.name))
        end
      end

      def relationship_parameter_names
        resource.relationships.parameter_names.map { member_name(Name::Field, it) }
      end

      def sorts = sort_names.map { member_name(Name::Sort, it) }

      def filters = filter_names.map { member_name(Name::Filter, it) }

      def anchors = resource.anchor_declarations.map { member_name(Name::Anchor, it.name) }

      def default_ordering
        edition.default_sorts.for(resource).transform_keys { member_name(Name::Sort, it) }
      end

      def include_paths = includes.map(&:path).uniq

      def include_targets = includes.to_h { [it.path, it.target] }

      def included_resources = includes.flat_map(&:resources).uniq

      private

      attr_reader :resource, :edition

      delegate :glossary, to: :edition, private: true

      def verify_edition!
        checked_names.each do |name|
          next unless edition.converts?(name)
          raise UnsupportedEdition,
                "#{resource}: #{name.value} uses a historical converter in this edition."
        end
      end

      def checked_names
        resource.attribute_declarations.map { scoped_name(Name::Field, it.name) } +
          sort_names.map { scoped_name(Name::Sort, it) } +
          resource.anchor_declarations.map { scoped_name(Name::Anchor, it.name) }
      end

      def sort_names = edition.sorts_for(resource).names

      def filter_names = edition.filters_for(resource).names

      def scoped_name(kind, value) = kind.new(value:, type: resource.type)

      def member_name(kind, value) = glossary.member_name(scoped_name(kind, value)).value

      def includes
        @includes ||=
          resource.include_paths.map do |path|
            Include.new(
              path: relationship_paths.member_path(path),
              resources: relationship_paths.resources_along(path),
            )
          end
      end

      def relationship_paths = @relationship_paths ||= RelationshipPaths.new(resource:, glossary:)
    end
  end
end
