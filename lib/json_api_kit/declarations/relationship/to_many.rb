# frozen_string_literal: true

module JsonApiKit
  module Declarations
    class Relationship
      class ToMany < Relationship
        def to_many? = true

        def parameter_name = "#{name.singularize}_ids"

        def parameter_type =
          ActiveSupportTypeExtensions::Array.new(element_type: resource.identifier_type)

        def linkage(records, filtering: {}) =
          Linkage::ToMany.new(records.page(resource.page_size), filtering:)

        def related_document = Document::Collection

        def linkage_document = Document::Relationship

        private

        def write_methods = [HttpMethod::PATCH, HttpMethod::POST, HttpMethod::DELETE]

        def input_contract = Request::Body::Contract::Relationship::ToMany
      end
    end
  end
end
