# frozen_string_literal: true

RSpec.describe ActiveSupportTypeExtensions::Boolean do
  subject(:type) { described_class.new(**options) }

  let(:options) { {} }

  it "is the type registered for :boolean" do
    expect(ActiveModel::Type.lookup(:boolean)).to be_a(described_class)
  end

  describe "#cast" do
    it "casts like ActiveModel's boolean by default", :aggregate_failures do
      expect(type.cast("true")).to eq(true)
      expect(type.cast("0")).to eq(false)
      expect(type.cast("")).to be_nil
      expect(type.cast("invalid")).to eq(true)
    end

    context "when strict" do
      let(:options) { { strict: true } }

      it "casts the values ActiveModel recognises", :aggregate_failures do
        [true, 1, "1", "t", "T", "true", "TRUE", "on", "ON"].each do |value|
          expect(type.cast(value)).to eq(true), "expected #{value.inspect} to cast to true"
        end
        [false, 0, "0", "f", "F", "false", "FALSE", "off", "OFF"].each do |value|
          expect(type.cast(value)).to eq(false), "expected #{value.inspect} to cast to false"
        end
      end

      it "casts anything else to nil", :aggregate_failures do
        [nil, "", "invalid", "yes", 2, 1.0, [], [true], { enabled: true }].each do |value|
          expect(type.cast(value)).to be_nil, "expected #{value.inspect} to cast to nil"
        end
      end
    end
  end

  describe "#==" do
    it "takes strictness into account", :aggregate_failures do
      expect(described_class.new(strict: true)).to eq(described_class.new(strict: true))
      expect(described_class.new(strict: true)).not_to eq(described_class.new)
      expect(described_class.new(strict: true).hash).not_to eq(described_class.new.hash)
    end
  end
end
