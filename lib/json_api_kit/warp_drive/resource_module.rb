# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class ResourceModule
      LEGACY_RESERVED_FIELDS = %w[
        _createSnapshot
        _isReloading
        adapterError
        belongsTo
        changedAttributes
        constructor
        currentState
        deleteRecord
        destroyRecord
        dirtyType
        errors
        hasDirtyAttributes
        hasMany
        id
        isDeleted
        isDestroyed
        isDestroying
        isEmpty
        isError
        isLoaded
        isLoading
        isNew
        isReloading
        isSaving
        isValid
        reload
        rollbackAttributes
        save
        serialize
        unloadRecord
      ].freeze
      private_constant :LEGACY_RESERVED_FIELDS

      attr_reader :destination

      delegate :resource, :owner, to: :entry

      def initialize(entry, edition:, destination:)
        @entry = entry
        @edition = edition
        @destination = destination
      end

      def attributes = @attributes ||= surface.attributes

      def relationships = @relationships ||= surface.relationships

      def wire_type = surface.type

      def file_stem = wire_type.underscore.dasherize

      def filename = "#{file_stem}.ts"

      def output_path = destination.output_path(self)

      def schema_name = "#{wire_type.underscore.camelize}Schema"

      def record_name = "#{wire_type.underscore.singularize.camelize}Record"

      def verify_fields!
        names = field_names
        verify_unique_field_names!(names)
        verify_reserved_fields!(names)
      end

      private

      attr_reader :entry, :edition

      def surface = @surface ||= Resource::Surface.new(resource, edition:)

      def field_names = attributes.map(&:name) + relationships.map(&:name)

      def verify_unique_field_names!(names)
        duplicate = names.tally.detect { |_, count| count > 1 }&.first
        return unless duplicate

        raise InvalidResourceGraph,
              "#{resource} declares duplicate wire field name #{duplicate.inspect}."
      end

      def verify_reserved_fields!(names)
        reserved = names.detect { LEGACY_RESERVED_FIELDS.include?(it) }
        return unless reserved

        raise ReservedField,
              "#{resource} field #{reserved.inspect} collides with a WarpDrive LegacyMode reserved name."
      end
    end
  end
end
