# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Collection < Resource
      def query_input = Document::Collection.input_class
    end
  end
end
