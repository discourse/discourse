# frozen_string_literal: true

RSpec.describe ActiveSupportTypeExtensions::JSON do
  subject(:type) { described_class.new }

  describe "registration" do
    subject(:registered_type) { ActiveModel::Type.lookup(:json) }

    it { is_expected.to be_a(described_class) }
  end

  describe "#cast" do
    subject(:cast_value) { type.cast(value) }

    context "when the value is a structured JSON value" do
      let(:value) { { "foo" => [1, nil, false] } }

      it "returns the value unchanged" do
        expect(cast_value).to eq(value)
      end
    end

    context "when the value is a JSON string" do
      let(:value) { '{"foo": 23}' }

      it "returns the string without parsing it" do
        expect(cast_value).to eq(value)
      end
    end

    context "when the value is nil" do
      let(:value) { nil }

      it { is_expected.to be_nil }
    end
  end

  describe "#serializable?" do
    it "returns false" do
      expect(type.serializable?({ "a" => 1 })).to be(false)
    end
  end
end
