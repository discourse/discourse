# frozen_string_literal: true

RSpec.describe ActiveSupportTypeExtensions do
  describe ".type" do
    subject(:resolved_type) { described_class.type(value, **options) }

    let(:options) { {} }

    context "when the value is nil" do
      let(:value) { nil }

      it { is_expected.to be_nil }

      context "when options are supplied" do
        let(:options) { { element_type: :string } }

        it "raises an argument error naming the options" do
          expect { resolved_type }.to raise_error(ArgumentError, /element_type.*require a type/i)
        end
      end
    end

    context "when the value is a symbol" do
      let(:value) { :string }

      it { is_expected.to be_a(ActiveModel::Type::String) }

      context "when options are supplied" do
        let(:value) { :array }
        let(:options) { { element_type: :string } }

        it "forwards options to ActiveModel::Type.lookup" do
          expect(resolved_type).to be_a(ActiveSupportTypeExtensions::Array).and have_attributes(
                  element_type: an_instance_of(ActiveModel::Type::String),
                )
        end
      end

      context "when the symbol is unknown" do
        let(:value) { :unknown }

        it "raises an argument error" do
          expect { resolved_type }.to raise_error(ArgumentError, /Unknown type/)
        end
      end
    end

    context "when the value is an ActiveModel::Type::Value instance" do
      let(:value) { ActiveModel::Type::String.new }

      it "returns the same instance" do
        expect(resolved_type).to equal(value)
      end

      context "when options are supplied" do
        let(:options) { { element_type: :string } }

        it "raises an argument error" do
          expect { resolved_type }.to raise_error(ArgumentError, /options.*type instance/i)
        end
      end
    end

    context "when the value is an unsupported object" do
      let(:value) { ActiveModel::Type::String }

      it "raises an argument error" do
        expect { resolved_type }.to raise_error(ArgumentError)
      end
    end
  end
end
