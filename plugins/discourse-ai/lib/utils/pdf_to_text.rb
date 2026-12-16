# frozen_string_literal: true

class DiscourseAi::Utils::PdfToText
  MAX_PDF_SIZE = 100.megabytes
  EXTRACTION_TIMEOUT_SECONDS = 15
  EXTRACTION_CPU_SECONDS = 15
  EXTRACTION_MEMORY_HEADROOM_BYTES = 256 * 1024 * 1024
  EXTRACTION_MAX_OUTPUT_BYTES = 20 * 1024 * 1024

  class Reader
    def initialize(upload:, user: nil, llm_model: nil, execution_context: nil)
      @extractor =
        DiscourseAi::Utils::PdfToText.new(
          upload: upload,
          user: user,
          llm_model: llm_model,
          execution_context:,
        )
      @enumerator = create_enumerator
      @buffer = +""
    end

    def read(length)
      return @buffer.slice!(0, length) if !@buffer.empty?

      begin
        @buffer << @enumerator.next
      rescue StopIteration
        return nil
      end

      @buffer.slice!(0, length)
    end

    private

    def create_enumerator
      Enumerator.new { |yielder| @extractor.extract_text { |chunk| yielder.yield(chunk || "") } }
    end
  end

  attr_reader :upload

  def self.as_fake_file(upload:, user: nil, llm_model: nil, execution_context: nil)
    Reader.new(upload: upload, user: user, llm_model: llm_model, execution_context:)
  end

  def initialize(upload:, user: nil, llm_model: nil, execution_context: nil)
    @upload = upload
    @user = user
    @llm_model = llm_model
    @execution_context = execution_context
  end

  def extract_text
    pdf_path =
      if upload.local?
        Discourse.store.path_for(upload)
      else
        Discourse.store.download(upload, max_file_size_kb: MAX_PDF_SIZE)
      end

    raise Discourse::InvalidParameters.new("Failed to download PDF") if pdf_path.nil?

    require "pdf/reader"

    file_path = pdf_path.respond_to?(:path) ? pdf_path.path : pdf_path.to_s
    read_paths = [file_path, Gem.loaded_specs["pdf-reader"]&.full_gem_path].compact
    pages =
      Discourse::SafeExec.fork(
        read: read_paths,
        timeout: EXTRACTION_TIMEOUT_SECONDS,
        cpu_seconds: EXTRACTION_CPU_SECONDS,
        memory_headroom_bytes: EXTRACTION_MEMORY_HEADROOM_BYTES,
        max_output_bytes: EXTRACTION_MAX_OUTPUT_BYTES,
      ) { PDF::Reader.open(file_path) { |reader| reader.pages.map(&:text) } }

    pages.each { |text| yield text }
  end
end
