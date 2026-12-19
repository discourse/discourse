# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class OwnedDirectory < Data.define(:path)
      Invalid = Class.new(Error)

      def self.wrap(value) = value.is_a?(self) ? value : new(value)

      def initialize(path:)
        clean = Pathname(path).cleanpath
        if invalid_path?(clean)
          raise Invalid,
                "Owned directory #{path} must be a subdirectory inside the repository root."
        end

        super(path: clean)
      end

      def contains?(file_path) = Pathname(file_path).cleanpath.to_s.start_with?("#{path}/")

      def contains_directory?(dir_path)
        candidate = Pathname(dir_path).cleanpath
        candidate == path || contains?(candidate)
      end

      def overlaps?(other) = contains_directory?(other.path) || other.contains?(path)

      def to_s = path.to_s

      private

      def invalid_path?(clean)
        clean.absolute? || clean.to_s == "." || clean.to_s == ".." || clean.to_s.start_with?("../")
      end
    end
  end
end
