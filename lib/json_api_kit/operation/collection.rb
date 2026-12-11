# frozen_string_literal: true

module JsonApiKit
  class Operation
    class Collection < Resource
      def document = Document::Collection
    end
  end
end
