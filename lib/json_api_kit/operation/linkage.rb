# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Linkage < Relationship
      def document = relationship.linkage_document
    end
  end
end
