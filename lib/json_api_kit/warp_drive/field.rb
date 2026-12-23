# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    module Field
      delegate :name, to: :member
      delegate :declaration, to: :member, private: true
      delegate :writable?, :always_readable?, to: :declaration, private: true

      def record_property = "#{readonly_modifier}#{name}#{optional_marker}: #{ts_type};"

      private

      def readonly_modifier = writable? ? "" : "readonly "

      def optional_marker = always_readable? ? "" : "?"
    end
  end
end
