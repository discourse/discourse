# frozen_string_literal: true

RSpec.describe Discourse::RouteRecognitionLimits do
  describe ".path_exceeds_limits?" do
    it "allows paths at the exact byte and separator ceilings and rejects one above" do
      expect(described_class.path_exceeds_limits?("/#{"a" * 10_499}")).to eq(false)
      expect(described_class.path_exceeds_limits?("/#{"a" * 10_500}")).to eq(true)
      expect(described_class.path_exceeds_limits?("/#{"a." * 63}")).to eq(false)
      expect(described_class.path_exceeds_limits?("/#{"a." * 64}")).to eq(true)
    end
  end
end
