# frozen_string_literal: true

RSpec.describe DiscourseAi::Completions::SandboxedDocumentExtractor do
  describe ".extract_text" do
<<<<<<< refs/backport/target
=======
    it "extracts HTML text including links in a sandboxed subprocess" do
      SiteSetting.allowed_href_schemes = "tel"

      Tempfile.create(%w[sample .html]) do |tempfile|
        tempfile.write(
          '<html><body><h1>Title</h1><p>Visit <a href="https://example.com">Example</a>, <a href="tel:123">Call</a>, or <a href="javascript:alert(1)">Blocked</a></p></body></html>',
        )
        tempfile.flush

        result = described_class.extract_text("html", tempfile.path)

        expect(result).to include("Title")
        expect(result).to include("[Example](https://example.com)")
        expect(result).to include("[Call](tel:123)")
        expect(result).to include("Blocked")
        expect(result).not_to include("javascript:")
      end
    end

    it "raises CommandError when output exceeds max_output_bytes" do
      Tempfile.create(%w[large .html]) do |tempfile|
        tempfile.write("<html><body><p>#{"a" * 4096}</p></body></html>")
        tempfile.flush

        expect {
          described_class.extract_text("html", tempfile.path, max_output_bytes: 256)
        }.to raise_error(Discourse::Utils::CommandError, /output exceeded 256 bytes/)
      end
    end

>>>>>>> refs/backport/source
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

      expect(pages).to eq(["Page 1", "Page 2"])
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
