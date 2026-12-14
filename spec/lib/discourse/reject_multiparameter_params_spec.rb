# frozen_string_literal: true

RSpec.describe Discourse::RejectMultiparameterParams do
  describe ".contains_multiparameter_key?" do
    it "returns false for empty collections, scalars, and regular keys" do
      expect(described_class.contains_multiparameter_key?({})).to eq(false)
      expect(described_class.contains_multiparameter_key?([])).to eq(false)
      expect(described_class.contains_multiparameter_key?("scalar")).to eq(false)
      expect(
        described_class.contains_multiparameter_key?(
          { "title" => "Hello", "tags" => %w[a b], "nested" => { "note(text)" => "ok" } },
        ),
      ).to eq(false)
    end

    it "detects Rails multiparameter keys at top level, inside nested hashes, and inside arrays" do
      expect(described_class.contains_multiparameter_key?({ "birthday(1)" => "2026" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "birthday(2i)" => "12" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "amount(3f)" => "1.5" })).to eq(true)
      expect(described_class.contains_multiparameter_key?({ "birthday(1i)": "2026" })).to eq(true)
      expect(
        described_class.contains_multiparameter_key?({ "user" => { "birthday(1i)" => "2026" } }),
      ).to eq(true)
      expect(
        described_class.contains_multiparameter_key?({ "items" => [{ "date(1i)" => "2026" }] }),
      ).to eq(true)
    end

    it "handles invalid UTF-8 keys ending with a closing parenthesis without raising" do
      invalid_utf8_match = (+"\xFF(1i)").force_encoding("UTF-8")
      invalid_utf8_non_match = (+"\xFF(abc)").force_encoding("UTF-8")

      expect(described_class.contains_multiparameter_key?({ invalid_utf8_match => "1" })).to eq(
        true,
      )
      expect(described_class.contains_multiparameter_key?({ invalid_utf8_non_match => "1" })).to eq(
        false,
      )
    end
  end
end
