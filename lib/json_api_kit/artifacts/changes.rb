# frozen_string_literal: true

module JsonApiKit
  module Artifacts
    class Changes
      def initialize(expected:, actual:)
        @expected = normalize(expected)
        @actual = normalize(actual)
      end

      def missing = (expected.keys - actual.keys).sort

      def outdated
        (expected.keys & actual.keys).select { expected[it] != actual[it] }.sort
      end

      def obsolete = (actual.keys - expected.keys).sort

      def writes = (missing + outdated).to_h { [it, expected[it]] }

      def empty? = expected == actual

      private

      attr_reader :expected, :actual

      def normalize(files) = files.transform_keys { Pathname(it).cleanpath }
    end
  end
end
