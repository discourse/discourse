# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::TypeSchema do
  let(:nullable) { false }

  describe ".for_attribute" do
    subject(:attribute_schema) do
      described_class.for_attribute(UserResource, declaration, nullable:)
    end

    context "when the attribute has a registered type" do
      let(:declaration) { JsonApiKit::Declarations::Attribute.new(:title, :string) }

      it "returns the JSON Schema for the declaration" do
        is_expected.to eq("type" => "string")
      end
    end

    context "when the attribute has no declared type" do
      let(:declaration) { JsonApiKit::Declarations::Attribute.new(:untyped) }

      it "identifies the resource and attribute in the error" do
        expect { attribute_schema }.to raise_error(
          described_class::Unregistered,
          /UserResource#untyped:.*no declared type/,
        )
      end
    end

    context "when an array has an unsupported element type" do
      let(:declaration) do
        JsonApiKit::Declarations::Attribute.new(
          :cells,
          :array,
          element_type: ActiveModel::Type::Value.new,
        )
      end

      it "identifies the resource and attribute on an unsupported element type" do
        expect { attribute_schema }.to raise_error(
          described_class::Unregistered,
          "UserResource#cells: unsupported attribute type ActiveModel::Type::Value.",
        )
      end
    end
  end

  describe "#to_h" do
    subject(:schema) { described_class.new(type, nullable:).to_h }

    context "when translating built-in scalar and object types" do
      let(:expected_schemas) do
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
      let(:schemas) do
        expected_schemas.keys.index_with do |name|
          described_class.new(ActiveModel::Type.lookup(name)).to_h
        end
      end

      it "returns the JSON Schema for each type" do
        expect(schemas).to eq(expected_schemas)
      end
    end

    context "when a scalar type is nullable" do
      let(:type) { ActiveModel::Type.lookup(:datetime) }
      let(:nullable) { true }

      it "allows null alongside the date-time string" do
        is_expected.to eq("type" => %w[string null], "format" => "date-time")
      end
    end

    context "when an unregistered type inherits from a built-in type" do
      let(:type) { Class.new(ActiveModel::Type::Integer).new }

      it "uses the schema of the built-in type" do
        is_expected.to eq("type" => "integer")
      end
    end

    context "when the type is json" do
      let(:type) { ActiveModel::Type.lookup(:json) }

      it "excludes null" do
        is_expected.to eq("not" => { "type" => "null" })
      end

      context "when the type is nullable" do
        let(:nullable) { true }

        it "allows any JSON value" do
          is_expected.to be_empty
        end
      end
    end

    context "when the type is a nested array of json" do
      let(:type) do
        ActiveSupportTypeExtensions.type(
          :array,
          element_type: ActiveSupportTypeExtensions.type(:array, element_type: :json),
        )
      end

      it "allows any JSON value in the inner array" do
        is_expected.to eq("type" => "array", "items" => { "type" => "array", "items" => {} })
      end

      context "when the type is nullable" do
        let(:nullable) { true }

        it "makes only the outer array nullable" do
          is_expected.to eq(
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
