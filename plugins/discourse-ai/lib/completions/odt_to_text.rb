# frozen_string_literal: true

module DiscourseAi
  module Completions
    class OdtToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("odt", path)
      end
    end
  end
end
