# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::SandboxedDocumentExtractor do
  describe ".extract_text" do
    it "raises ArgumentError for unsupported formats" do
      expect { described_class.extract_text("unknown", "/tmp/file") }.to raise_error(
        ArgumentError,
        /Unsupported format/,
      )
    end
  end

  describe ".extract_pdf_pages" do
    it "extracts PDF pages in a sandboxed subprocess" do
      pdf_path = File.expand_path("../../fixtures/rag/2-page.pdf", __dir__)
      pages = described_class.extract_pdf_pages(pdf_path)

      expect(pages).to eq(["| 猫 | cat | 貓 |", "| 犬 | dog | 狗 |"])
    end

    it "raises CommandError when output exceeds max_output_bytes" do
      pdf_path = File.expand_path("../../fixtures/rag/2-page.pdf", __dir__)

      expect { described_class.extract_pdf_pages(pdf_path, max_output_bytes: 8) }.to raise_error(
        Discourse::Utils::CommandError,
        /output exceeded 8 bytes/,
      )
    end
  end
end
