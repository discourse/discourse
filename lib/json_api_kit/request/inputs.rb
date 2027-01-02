# frozen_string_literal: true

module JsonApiKit
  class Request
    class Inputs
      delegate :query_parameters, to: :request, private: true

      def initialize(request, resource:, query_input: Input::Individual, body: Body)
        @request = request
        @resource = resource
        @query_input = query_input
        @body_class = body
        verify_request
        @query = verify(parse_query)
      end

      attr_reader :query

      def body = @body ||= verify(parse_body)

      private

      attr_reader :request, :resource, :query_input, :body_class

      def verify_request = nil

      def parse_query = query_input.new(query_parameters, resource:, edition: resource.edition)

      def parse_body = body_class.read(request, resource:)

      def verify(input)
        raise Invalid.new(input.refusals) if input.invalid?
        input
      end
    end
  end
end
