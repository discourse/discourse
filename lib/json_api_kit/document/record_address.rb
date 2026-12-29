# frozen_string_literal: true

module JsonApiKit
  class Document
    class RecordAddress
      class Unaddressable
        def location_header = {}

        def document_links(_links) = {}

        def resource_links = {}

        def relationship_links(_name, parameters: {}, pages: {}) = {}
      end

      def self.for(record, urls:)
        record.addressable? ? new(urls.for(record)) : Unaddressable.new
      end

      def initialize(url)
        @url = url
      end

      def location_header = { "Location" => url.to_s }

      def document_links(links) = links

      def resource_links = { self: url.to_s }

      def relationship_links(name, parameters: {}, pages: {})
        relationship_url = url.relationship(name, parameters:)
        { self: relationship_url.to_s, related: url.related(name, parameters:).to_s }.merge(
          PageLinks.new(relationship_url, pages).to_h,
        )
      end

      private

      attr_reader :url
    end
  end
end
