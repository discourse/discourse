# frozen_string_literal: true

module DiscourseAi
  module Completions
    class XlsxToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("xlsx", path)
      end
    end
  end
end
