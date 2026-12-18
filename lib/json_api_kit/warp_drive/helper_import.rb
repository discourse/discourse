# frozen_string_literal: true

module JsonApiKit
  module WarpDrive
    HelperImport =
      Data.define(:name, :type_only) do
        class << self
          def type(name) = new(name:, type_only: true)

          def runtime(name) = new(name:, type_only: false)
        end

        def type_only? = type_only

        def sort_key = [name.downcase, type_only? ? 0 : 1]

        def to_s = type_only? ? "type #{name}" : name
      end
  end
end
