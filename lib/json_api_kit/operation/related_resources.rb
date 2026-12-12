# frozen_string_literal: true

module JsonApiKit
  class Operation
    class RelatedResources < Relationship
      def document = relationship.related_document
    end
  end
end
