# frozen_string_literal: true

module JsonApiKit
  class Endpoint
    class Path
      Unsupported = Class.new(StandardError)

      FORMAT_SUFFIX = "(.:format)"
      PARAMETER_PATTERN = /:([A-Za-z_][A-Za-z0-9_]*)/
      private_constant :FORMAT_SUFFIX, :PARAMETER_PATTERN

      def self.from_pattern(pattern)
        if pattern.spec.any? { it.type == :STAR }
          raise Unsupported, "glob segments are not supported."
        end
        raw = pattern.spec.to_s.delete_suffix(FORMAT_SUFFIX)
        raise Unsupported, "optional path segments are not supported." if raw.include?("(")

        new(raw, constraints: pattern.requirements.keys)
      end

      attr_reader :parameters

      def initialize(pattern, constraints: [])
        @pattern = -pattern.to_s
        @parameters = @pattern.scan(PARAMETER_PATTERN).flatten.map(&:to_sym).freeze
        @constraints = constraints.map(&:to_sym).freeze
      end

      def to_s = pattern

      def dynamic?(parameter) = parameters.include?(parameter.to_sym)

      def constrained?(parameter) = constraints.include?(parameter.to_sym)

      def resolve(parameter, value)
        key = parameter.to_sym
        segment = /:#{Regexp.escape(key.to_s)}(?![A-Za-z0-9_])/
        self.class.new(pattern.sub(segment) { value.to_s }, constraints: constraints.without(key))
      end

      def template
        pattern.gsub(PARAMETER_PATTERN) { yield(Regexp.last_match(1).to_sym) }
      end

      def ==(other) = other.instance_of?(self.class) && other.to_s == pattern

      def eql?(other) = self == other

      def hash = [self.class, pattern].hash

      private

      attr_reader :pattern, :constraints
    end
  end
end
