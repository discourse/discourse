# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryParamsType do
  subject(:type) { described_class.new }

  describe "#cast" do
    subject(:cast_value) { type.cast(value) }

    context "when the value is a hash of scalar and list values" do
      let(:value) { { count: 23, flag: false, empty: nil, ids: [1, nil, 2] } }

      it "normalizes keys and scalar or list values to strings" do
        expect(cast_value).to eq(
          "count" => "23",
          "flag" => "false",
          "empty" => nil,
          "ids" => "1,#null,2",
        )
      end
    end

    context "when the value is an empty hash" do
      let(:value) { {} }

      it { is_expected.to eq({}) }
    end

    context "when the value is nil" do
      let(:value) { nil }

      it { is_expected.to be_nil }
    end

    context "when the value is a string" do
      let(:value) { '{"count": 23}' }

      it { is_expected.to be_nil }
    end

    context "when the value is an array" do
      let(:value) { [1, 2] }

      it { is_expected.to be_nil }
    end

    context "when the hash contains a nested hash" do
      let(:value) { { "nested" => { "bar" => 1 } } }

      it { is_expected.to be_nil }
    end

    context "when the hash contains a nested array" do
      let(:value) { { "ids" => [[1]] } }

      it { is_expected.to be_nil }
    end

    context "when the hash contains an array of hashes" do
      let(:value) { { "ids" => [{ "a" => 1 }] } }

      it { is_expected.to be_nil }
    end
  end
end
