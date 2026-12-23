# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class Relationship < Data.define(:member, :target)
      include Field

      def self.for(member:, target:)
        (member.declaration.to_many? ? ToMany : ToOne).new(member:, target:)
      end

      class ToOne < Relationship
        def ts_type = "#{target.record_name} | null"

        def schema_field = "belongsTo(\"#{name}\", \"#{target.wire_type}\")"

        def helper_imports = [HelperImport.runtime("belongsTo")]
      end

      class ToMany < Relationship
        def ts_type = "HasMany<#{target.record_name}>"

        def schema_field = "hasMany(\"#{name}\", \"#{target.wire_type}\")"

        def helper_imports = [HelperImport.type("HasMany"), HelperImport.runtime("hasMany")]
      end
    end
  end
end
