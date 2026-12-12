# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::DocumentSchema do
  subject(:ref) { described_class.new(document_class, resource, components:).ref }

  let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }
  let(:author_resource) do
    Class.new(JsonApiKit::Resource) do
      model User
      type :users
      attribute :username, :string
    end
  end
  let(:topic_resource) do
    authors = author_resource
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string
      has_one :author, resource: authors
    end
  end

  describe "#ref" do
    context "when rendering Document::Individual for an addressable resource with includes" do
      let(:document_class) { JsonApiKit::Document::Individual }
      let(:resource) { topic_resource }
      let(:schema) { components.to_h.dig("schemas", "TopicsDocument") }

      it "emits data, discriminated included array, and required self link", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/TopicsDocument")
        expect(schema).to eq(
          "type" => "object",
          "additionalProperties" => false,
          "required" => %w[data included links],
          "properties" => {
            "data" => {
              "$ref" => "#/components/schemas/TopicsResource",
            },
            "included" => {
              "type" => "array",
              "items" => {
                "oneOf" => [{ "$ref" => "#/components/schemas/UsersResource" }],
                "discriminator" => {
                  "propertyName" => "type",
                  "mapping" => {
                    "users" => "#/components/schemas/UsersResource",
                  },
                },
              },
            },
            "links" => {
              "type" => "object",
              "additionalProperties" => false,
              "required" => ["self"],
              "properties" => {
                "self" => {
                  "$ref" => "#/components/schemas/DocumentSelfLink",
                },
              },
            },
          },
        )
      end
    end

    context "when rendering Document::Individual for an unaddressable resource without includes" do
      let(:document_class) { JsonApiKit::Document::Individual }
      let(:resource) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :ephemeral_reports
          addressable false
          attribute :duration, :float
        end
      end
      let(:schema) { components.to_h.dig("schemas", "EphemeralReportsDocument") }

      it "omits links and constrains included to empty array", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/EphemeralReportsDocument")
        expect(schema).to include("required" => %w[data included])
        expect(schema.fetch("properties")).not_to have_key("links")
        expect(schema.dig("properties", "included")).to eq("type" => "array", "maxItems" => 0)
      end
    end

    context "when rendering Document::Collection" do
      let(:document_class) { JsonApiKit::Document::Collection }
      let(:resource) { topic_resource }
      let(:schema) { components.to_h.dig("schemas", "TopicsCollectionDocument") }

      it "emits array data and page links", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/TopicsCollectionDocument")
        expect(schema.dig("properties", "data")).to eq(
          "type" => "array",
          "items" => {
            "$ref" => "#/components/schemas/TopicsResource",
          },
        )
        expect(schema.dig("properties", "links", "properties")).to eq(
          "self" => {
            "$ref" => "#/components/schemas/DocumentSelfLink",
          },
          "prev" => {
            "type" => %w[string null],
          },
          "next" => {
            "type" => %w[string null],
          },
        )
      end
    end

    context "when rendering Document::RelatedResource" do
      let(:document_class) { JsonApiKit::Document::RelatedResource }
      let(:resource) { author_resource }
      let(:schema) { components.to_h.dig("schemas", "UsersRelatedDocument") }

      it "emits nullable resource data and required links", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/UsersRelatedDocument")
        expect(schema.dig("properties", "data")).to eq(
          "oneOf" => [{ "$ref" => "#/components/schemas/UsersResource" }, { "type" => "null" }],
        )
        expect(schema.fetch("required")).to eq(%w[data included links])
      end
    end

    context "when rendering to-many Document::Relationship" do
      let(:document_class) { JsonApiKit::Document::Relationship }
      let(:resource) { author_resource }
      let(:schema) { components.to_h.dig("schemas", "UsersToManyLinkageDocument") }

      it "emits array identifier data and an empty included array", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/UsersToManyLinkageDocument")
        expect(schema.dig("properties", "included")).to eq("type" => "array", "maxItems" => 0)
        expect(schema.dig("properties", "data")).to eq(
          "type" => "array",
          "items" => {
            "$ref" => "#/components/schemas/UsersIdentifier",
          },
        )
      end
    end

    context "when rendering Document::Relationship::ToOne" do
      let(:document_class) { JsonApiKit::Document::Relationship::ToOne }
      let(:resource) { author_resource }
      let(:schema) { components.to_h.dig("schemas", "UsersToOneLinkageDocument") }

      it "emits nullable identifier data and an empty included array", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/UsersToOneLinkageDocument")
        expect(schema.dig("properties", "included")).to eq("type" => "array", "maxItems" => 0)
        expect(schema.dig("properties", "data")).to eq(
          "oneOf" => [{ "$ref" => "#/components/schemas/UsersIdentifier" }, { "type" => "null" }],
        )
      end
    end

    context "when the document class is unsupported" do
      let(:document_class) { Class.new }
      let(:resource) { author_resource }

      it "raises ArgumentError" do
        expect { ref }.to raise_error(ArgumentError, /unsupported document/)
      end
    end
  end
end
