# frozen_string_literal: true

module DiscourseAi
  module Completions
    class RtfToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("rtf", path)
      end
    end
  end
end
