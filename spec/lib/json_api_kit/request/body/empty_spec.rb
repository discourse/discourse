# frozen_string_literal: true

RSpec.describe JsonApiKit::Request::Body::Empty do
  subject(:body) { described_class.new }

  it { is_expected.not_to be_invalid }

  describe "#parameters" do
    subject(:parameters) { body.parameters }

    it { is_expected.to eq({}) }
  end

  describe "#validation_errors" do
    subject(:validation_errors) { body.validation_errors(errors) }

    let(:errors) { Group.new.errors }
    let(:sources) { validation_errors.map(&:source) }
    let(:details) { validation_errors.map(&:detail) }

    before { errors.add(:name, :blank) }

    it "omits the error source" do
      expect(sources).to contain_exactly({})
    end

    it "includes the attribute name in the detail" do
      expect(details).to contain_exactly("Name can't be blank")
    end
  end
end
