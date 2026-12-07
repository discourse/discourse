# frozen_string_literal: true

module JsonApiKit
  class Request
    class Inputs
      def self.for(action)
        case action.kind
        when :read, :create
          self
        when :update
          Update
        when :delete
          Delete
        when :transition
          Transition
        else
          raise ArgumentError, "Unknown action kind: #{action.kind.inspect}."
        end.new(action.request, resource: action.resource)
      end

      delegate :query_parameters, :raw_post, to: :request, private: true

      def initialize(request, resource:)
        @request = request
        @resource = resource
        verify_request
        @query = verify(parse_query)
      end

      attr_reader :query

      def body = @body ||= verify(parse_body)

      private

      attr_reader :request, :resource

      def verify_request = nil

      def parse_query
        Input::Individual.new(query_parameters, resource:, edition: resource.edition)
      end

      def parse_body = Body.parse(raw_post, resource:)

      def verify(input)
        raise Invalid.new(input.refusals) if input.invalid?
        input
      end
    end
  end
end
