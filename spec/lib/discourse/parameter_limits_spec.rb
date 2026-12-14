# frozen_string_literal: true

RSpec.describe Discourse::ParameterLimits do
  describe ".validate!" do
    it "allows structures at the exact depth and array limits and rejects one above" do
      depth_32 = 32.times.reduce(1) { |acc, _| { "a" => acc } }
      expect(described_class.validate!(depth_32)).to eq(0)

      depth_33 = { "a" => depth_32 }
      expect { described_class.validate!(depth_33) }.to raise_error(
        described_class::Exceeded,
        /depth/,
      )

      array_1000 = { "ids" => Array.new(1000, 1) }
      expect(described_class.validate!(array_1000)).to eq(0)

      array_1001 = { "ids" => Array.new(1001, 1) }
      expect { described_class.validate!(array_1001) }.to raise_error(
        described_class::Exceeded,
        /array length/,
      )
    end

    it "counts 30,003 nodes for a 10,000-part S3 multipart completion payload within the S3 budget" do
      payload = {
        "unique_identifier" => "abc",
        "parts" => Array.new(10_000) { |i| { "part_number" => i + 1, "etag" => "e" } },
      }

      expect(
        described_class.validate!(payload, budget: described_class::S3_COMPLETE_MULTIPART_BUDGET),
      ).to eq(0)
    end

    it "matches Rails multiparameter key forms across nested hashes" do
      tree = { "a(1)" => "1", "b(2i)" => "2", "nested" => { "c(3f)" => "3", "regular" => "ok" } }

      expect(described_class.validate!(tree)).to eq(3)
    end
  end
end
