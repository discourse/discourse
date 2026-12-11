# frozen_string_literal: true

module DiscourseMcp
  class Catalog
    def self.exposed(kind)
      policies = McpPrimitive.exposed.where(kind: kind.to_s).pluck(:identifier).to_set
      return [] if policies.empty?

      DiscourseMcp
        .registry
        .all(kind)
        .select do |primitive|
          policies.include?(primitive.policy_identifier) && primitive.available?
        end
    end

    def initialize(request_context:)
      @request_context = request_context
    end

    def list(kind)
      self
        .class
        .exposed(kind)
        .select { |primitive| request_context.has_scopes?(primitive.required_scopes) }
    end

    def find(kind, identifier)
      primitive = find_exposed(kind, identifier)
      primitive if primitive && request_context.has_scopes?(primitive.required_scopes)
    end

    def find_exposed(kind, identifier)
      primitive = DiscourseMcp.registry.find(kind, identifier)
      return unless primitive&.available?

      if McpPrimitive.exposed.exists?(kind: kind.to_s, identifier: primitive.policy_identifier)
        primitive
      end
    end

    private

    attr_reader :request_context
  end
end
