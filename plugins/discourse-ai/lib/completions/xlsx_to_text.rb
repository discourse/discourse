# frozen_string_literal: true

<<<<<<< refs/backport/target
require "nokogiri"
require "pathname"
require "compression/safe_zip_reader"

=======
>>>>>>> refs/backport/source
module DiscourseAi
  module Completions
    class XlsxToText
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("xlsx", path)
      end
    end
  end
end
