# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    class Attribute < Data.define(:member, :translation)
      include Field

      def self.for(member:, resource:)
        new(member:, translation: TypeTranslation.for_attribute(resource, member.declaration))
      end

      delegate :ts_type, :helper_imports, to: :translation
    end
  end
end
