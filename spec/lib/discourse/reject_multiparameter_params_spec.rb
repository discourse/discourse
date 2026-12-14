# frozen_string_literal: true

RSpec.describe Discourse::RejectMultiparameterParams do
  describe ".contains_multiparameter_key?" do
    it "returns false for empty collections, scalars, URLs, and spaced labels" do
      expect(described_class.contains_multiparameter_key?({})).to eq(false)
      expect(described_class.contains_multiparameter_key?([])).to eq(false)
      expect(described_class.contains_multiparameter_key?("scalar")).to eq(false)
      expect(
        described_class.contains_multiparameter_key?(
          {
            "title" => "Hello",
            "tags" => %w[a b],
            "Rating (1)" => "5",
            "Score (2)" => "10",
            "image_sizes" => {
              "https://example.com/logo.png?edition=(1)" => {
                "width" => 244,
                "height" => 244,
              },
              "https://example.com/images/architecture_diagram_(1)" => {
                "width" => 600,
                "height" => 400,
              },
            },
            "nested" => {
              "note(text)" => "ok",
            },
          },
        ),
      ).to eq(false)
    end

    it "detects Rails multiparameter keys at top level, inside nested hashes, and inside arrays" do
      expect(described_class.contains_multiparameter_key?({ "birthday(1)" => "2026" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "birthday(2i)" => "12" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "smtp-id(3f)" => "1.5" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "birthday(1i)": "2026" })).to eq(true)
      expect(
        described_class.contains_multiparameter_key?({ "user" => { "birthday(1i)" => "2026" } }),
      ).to eq(true)
      expect(
        described_class.contains_multiparameter_key?({ "items" => [{ "date(1i)" => "2026" }] }),
      ).to eq(true)
    end

    it "handles invalid UTF-8 and ASCII-incompatible encodings without raising" do
      invalid_utf8 = (+"field\xFF(1i)").force_encoding("UTF-8")

      expect(described_class.contains_multiparameter_key?({ invalid_utf8 => "1" })).to eq(false)
      expect(
        described_class.contains_multiparameter_key?(
          { "birthday(1i)".encode("UTF-16BE") => "2026" },
        ),
      ).to eq(true)
      expect(
        described_class.contains_multiparameter_key?(
          { "birthday(1i)".encode("UTF-16LE") => "2026" },
        ),
      ).to eq(true)
      expect(
        described_class.contains_multiparameter_key?({ "title".encode("UTF-16BE") => "ok" }),
      ).to eq(false)
    end
  end
end
