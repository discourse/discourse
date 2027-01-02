# frozen_string_literal: true

module JsonApiKit
  class Operation
    class RelatedResources < Relationship
      def query_input = relationship.related_document.input_class
    end
  end
end
