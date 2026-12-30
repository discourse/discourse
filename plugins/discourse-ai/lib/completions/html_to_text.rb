# frozen_string_literal: true

module DiscourseAi
  module Completions
    class HtmlToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("html", path)
      end
    end
  end
end
