# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Relationship < Operation
      attr_reader :relationship

      def initialize(resource:, relationship:)
        super(resource:)
        @relationship = relationship
      end

      def subject = relationship.resource

      def ==(other)
        super && other.relationship == relationship
      end

      def hash = [self.class, resource, relationship].hash
    end
  end
end
