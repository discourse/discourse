# frozen_string_literal: true

module DiscourseAi
  module Completions
    class OdsToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("ods", path)
      end
    end
  end
end
