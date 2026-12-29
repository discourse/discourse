# frozen_string_literal: true

RSpec.describe ActiveSupportTypeExtensions::Hash do
  subject(:type) { described_class.new }

  describe "registration" do
    subject(:registered_type) { ActiveModel::Type.lookup(:hash) }

    it { is_expected.to be_a(described_class) }
  end

  describe "#cast" do
    subject(:cast_value) { type.cast(value) }

    context "when the value is a hash" do
      let(:value) { { "foo" => 23, "bar" => "baz" } }

      it "returns the hash" do
        expect(cast_value).to eq(value)
      end
    end

    context "when the value is a hash with indifferent access" do
      let(:value) { { foo: 23 }.with_indifferent_access }

      it "returns the hash" do
        expect(cast_value).to eq(value)
      end
    end

    context "when the value is nil" do
      let(:value) { nil }

      it { is_expected.to be_nil }
    end

    context "when the value is a string" do
      let(:value) { '{"foo": 23}' }

      it { is_expected.to be_nil }
    end

    context "when the value is an array" do
      let(:value) { [1, 2] }

      it { is_expected.to be_nil }
    end
  end
end
