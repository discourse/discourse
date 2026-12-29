# frozen_string_literal: true

module DiscourseAi
  module Completions
    class DocxToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("docx", path)
      end
    end
  end
end
