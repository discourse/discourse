# frozen_string_literal: true

RSpec.describe JsonApiKit::WarpDrive::TypeTranslation do
  describe ".for_attribute" do
    subject(:ts_type) { result.ts_type }

    let(:result) { described_class.for_attribute(resource, declaration) }
    let(:resource) { Class.new(JsonApiKit::Resource) { type :items } }

    def attribute(type, **options)
      JsonApiKit::Declarations::Attribute.new(:value, type, **options)
    end

    context "when the attribute type is :string" do
      let(:declaration) { attribute(:string) }

      it { is_expected.to eq("string") }

      it "requires no helper imports" do
        expect(result.helper_imports).to be_empty
      end
    end

    context "when the attribute type is :symbol" do
      let(:declaration) { attribute(:symbol) }

      it { is_expected.to eq("string") }
    end

    context "when the attribute type is :integer" do
      let(:declaration) { attribute(:integer) }

      it { is_expected.to eq("number") }
    end

    context "when the attribute type is :big_integer" do
      let(:declaration) { attribute(:big_integer) }

      it { is_expected.to eq("number") }
    end

    context "when the attribute type is :float" do
      let(:declaration) { attribute(:float) }

      it { is_expected.to eq("number") }
    end

    context "when the attribute type is :decimal" do
      let(:declaration) { attribute(:decimal) }

      it { is_expected.to eq("string") }
    end

    context "when the attribute type is :boolean" do
      let(:declaration) { attribute(:boolean) }

      it { is_expected.to eq("boolean") }
    end

    context "when the attribute type is :date" do
      let(:declaration) { attribute(:date) }

      it { is_expected.to eq("string") }
    end

    context "when the attribute type is :datetime" do
      let(:declaration) { attribute(:datetime) }

      it { is_expected.to eq("string") }
    end

    context "when the attribute type is :time" do
      let(:declaration) { attribute(:time) }

      it { is_expected.to eq("string") }
    end

    context "when the attribute type is :hash" do
      let(:declaration) { attribute(:hash) }

      it { is_expected.to eq("Record<string, unknown>") }
    end

    context "when the attribute is nullable" do
      let(:declaration) { attribute(:string, nullable: true) }

      it { is_expected.to eq("string | null") }
    end

    context "when the attribute type is :json and non-nullable" do
      let(:declaration) { attribute(:json) }

      it { is_expected.to eq("NonNullable<JsonValue>") }

      it "requires the JsonValue helper import" do
        expect(result.helper_imports).to contain_exactly(
          JsonApiKit::WarpDrive::HelperImport.type("JsonValue"),
        )
      end
    end

    context "when the attribute type is :json and nullable" do
      let(:declaration) { attribute(:json, nullable: true) }

      it { is_expected.to eq("JsonValue") }
    end

    context "when the attribute is an array of strings" do
      let(:declaration) { attribute(:array, element_type: :string) }

      it { is_expected.to eq("string[]") }
    end

    context "when the attribute is a non-nullable array of :json" do
      let(:declaration) { attribute(:array, element_type: :json) }

      it { is_expected.to eq("JsonValue[]") }
    end

    context "when the attribute is a nested array of :json" do
      let(:row_type) { ActiveSupportTypeExtensions.type(:array, element_type: :json) }
      let(:declaration) { attribute(:array, element_type: row_type) }

      it { is_expected.to eq("JsonValue[][]") }

      it "requires the JsonValue helper import" do
        expect(result.helper_imports).to contain_exactly(
          JsonApiKit::WarpDrive::HelperImport.type("JsonValue"),
        )
      end
    end

    context "when the attribute is a nullable array of :json" do
      let(:declaration) { attribute(:array, element_type: :json, nullable: true) }

      it { is_expected.to eq("JsonValue[] | null") }
    end

    context "when the attribute has no declared type" do
      let(:declaration) { attribute(nil) }

      it "raises Unregistered" do
        expect { result }.to raise_error(described_class::Unregistered, /no declared type/)
      end
    end

    context "when an array attribute omits element_type" do
      let(:declaration) { attribute(:array) }

      it "raises Unregistered" do
        expect { result }.to raise_error(described_class::Unregistered, /element_type/)
      end
    end

    context "when the attribute uses an unsupported custom type" do
      let(:custom_type) { Class.new(ActiveModel::Type::Value).new }
      let(:declaration) { attribute(custom_type) }

      it "raises Unregistered" do
        expect { result }.to raise_error(described_class::Unregistered, /unsupported/)
      end
    end

    context "when an array has an unsupported element type" do
      let(:resource) { UserResource }
      let(:declaration) { attribute(:array, element_type: ActiveModel::Type::Value.new) }

      it "identifies the resource and attribute in the error" do
        expect { result }.to raise_error(
          described_class::Unregistered,
          /UserResource#value:.*unsupported attribute type/,
        )
      end
    end
  end
end
