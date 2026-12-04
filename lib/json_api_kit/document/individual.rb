# frozen_string_literal: true

module JsonApiKit
  class Document
    class Individual < Document
      class << self
        def input_class = Request::Input::Individual

        def for(id, parameters, resource:, client:)
          build(parameters, resource:, client:) { |params, instance| instance.find(id, params) }
        end

        def from(record, **context) = from_records([record], **context)
      end

      def headers(status: self.status)
        return {} unless Rack::Utils.status_code(status) == 201
        record_address.location_header
      end

      private

      def primary_records = [query.record]

      def data = ResourceObject.new(contents.primary.sole, client:, fieldsets:).to_h

      def links = record_address.document_links(super)

      def record_address = @record_address ||= RecordAddress.for(query.record, urls:)
    end
  end
end
