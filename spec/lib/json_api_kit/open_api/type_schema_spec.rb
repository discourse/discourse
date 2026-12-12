# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::TypeSchema do
  subject(:schema) { described_class.new(type, nullable:).to_h }

  let(:nullable) { false }

  describe ".for_attribute" do
    subject(:attribute_schema) do
      described_class.for_attribute(UserResource, declaration, nullable:)
    end

    context "when the attribute has a registered type" do
      let(:declaration) { JsonApiKit::Declarations::Attribute.new(:title, :string) }

      it "returns the JSON Schema for the declaration" do
        expect(attribute_schema).to eq("type" => "string")
      end
    end

    context "when the attribute type is unregistered" do
      let(:declaration) { JsonApiKit::Declarations::Attribute.new(:untyped) }

      it "prefixes Unregistered with the resource and attribute name" do
        expect { attribute_schema }.to raise_error(
          described_class::Unregistered,
          /UserResource#untyped:.*no declared type/,
        )
      end
    end
  end

  describe "#to_h" do
    let(:scalar_cases) do
      {
        string: {
          "type" => "string",
        },
        symbol: {
          "type" => "string",
        },
        integer: {
          "type" => "integer",
        },
        big_integer: {
          "type" => "integer",
          "format" => "int64",
        },
        float: {
          "type" => "number",
        },
        decimal: {
          "type" => "string",
        },
        boolean: {
          "type" => "boolean",
        },
        date: {
          "type" => "string",
          "format" => "date",
        },
        datetime: {
          "type" => "string",
          "format" => "date-time",
        },
        time: {
          "type" => "string",
          "format" => "date-time",
        },
        hash: {
          "type" => "object",
        },
      }
    end

    it "translates every supported scalar and object type" do
      expect(
        scalar_cases.keys.to_h do |name|
          [name, described_class.new(ActiveModel::Type.lookup(name)).to_h]
        end,
      ).to eq(scalar_cases)
    end

    context "when a scalar type is nullable" do
      let(:type) { ActiveModel::Type.lookup(:datetime) }
      let(:nullable) { true }

      it { is_expected.to eq("type" => %w[string null], "format" => "date-time") }
    end

    context "with a non-null json type" do
      let(:type) { ActiveModel::Type.lookup(:json) }

      it { is_expected.to eq("not" => { "type" => "null" }) }
    end

    context "with a nullable json type" do
      let(:type) { ActiveModel::Type.lookup(:json) }
      let(:nullable) { true }

      it { is_expected.to eq({}) }
    end

    context "with a nested array of json cells" do
      let(:type) do
        ActiveSupportTypeExtensions.type(
          :array,
          element_type: ActiveSupportTypeExtensions.type(:array, element_type: :json),
        )
      end

      it { is_expected.to eq("type" => "array", "items" => { "type" => "array", "items" => {} }) }

      context "when nullable" do
        let(:nullable) { true }

        it "makes only the outer array nullable" do
          expect(schema).to eq(
            "type" => %w[array null],
            "items" => {
              "type" => "array",
              "items" => {
              },
            },
          )
        end
      end
    end

    context "when the type is nil" do
      let(:type) { nil }

      it "raises Unregistered" do
        expect { schema }.to raise_error(described_class::Unregistered, /no declared type/)
      end
    end

    context "when an array has no element_type" do
      let(:type) { ActiveSupportTypeExtensions.type(:array) }

      it "raises Unregistered" do
        expect { schema }.to raise_error(described_class::Unregistered, /element_type/)
      end
    end

    context "when the type is an unregistered ActiveModel::Type::Value subclass" do
      let(:type) { Class.new(ActiveModel::Type::Value).new }

      it "raises Unregistered" do
        expect { schema }.to raise_error(described_class::Unregistered, /unsupported/)
      end
    end
  end
end
