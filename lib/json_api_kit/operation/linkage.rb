# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Linkage < Relationship
      def query_input = relationship.linkage_document.input_class
    end
  end
end
