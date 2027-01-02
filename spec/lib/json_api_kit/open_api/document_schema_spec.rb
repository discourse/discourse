# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::DocumentSchema do
  describe "#ref" do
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
    let(:report_resource) do
      Class.new(JsonApiKit::Resource) do
        model Topic
        type :ephemeral_reports
        addressable false
        attribute :duration, :float
      end
    end
    let(:schemas) { components.to_h.fetch("schemas") }
    let(:properties) { schema.fetch("properties") }
    let(:links) { properties.dig("links", "properties") }

    context "when the document is Document::Individual" do
      let(:document_class) { JsonApiKit::Document::Individual }

      before { ref }

      context "when the resource is addressable" do
        let(:resource) { topic_resource }
        let(:schema) { schemas.fetch("TopicsDocument") }

        it "returns a reference to TopicsDocument" do
          is_expected.to eq("$ref" => "#/components/schemas/TopicsDocument")
        end

        it "requires links alongside data and included" do
          expect(schema).to include(
            "type" => "object",
            "additionalProperties" => false,
            "required" => contain_exactly("data", "included", "links"),
          )
        end

        it "references TopicsResource for data" do
          expect(properties.fetch("data")).to eq("$ref" => "#/components/schemas/TopicsResource")
        end

        it "identifies included authors by resource type" do
          expect(properties.fetch("included")).to eq(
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
          )
        end

        it "requires the document self link" do
          expect(properties.fetch("links")).to eq(
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["self"],
            "properties" => {
              "self" => {
                "$ref" => "#/components/schemas/DocumentSelfLink",
              },
            },
          )
        end

        context "when the resource includes multiple resource types" do
          let(:resource) do
            authors = author_resource
            topics = topic_resource
            Class.new(JsonApiKit::Resource) do
              model Post
              type :posts
              has_one :author, resource: authors
              has_one :topic, resource: topics
            end
          end
          let(:schema) { schemas.fetch("PostsDocument") }
          let(:items) { properties.dig("included", "items") }
          let(:mapping) { items.dig("discriminator", "mapping") }

          it "orders included schemas by wire type" do
            expect(items.fetch("oneOf")).to eq(
              [
                { "$ref" => "#/components/schemas/TopicsResource" },
                { "$ref" => "#/components/schemas/UsersResource" },
              ],
            )
          end

          it "orders the discriminator mapping by wire type" do
            expect(mapping.keys).to eq(%w[topics users])
          end
        end
      end

      context "when the resource is not addressable" do
        let(:resource) { report_resource }
        let(:schema) { schemas.fetch("EphemeralReportsDocument") }

        it "returns a reference to EphemeralReportsDocument" do
          is_expected.to eq("$ref" => "#/components/schemas/EphemeralReportsDocument")
        end

        it "requires only data and included" do
          expect(schema.fetch("required")).to contain_exactly("data", "included")
        end

        it "omits links" do
          expect(properties).not_to have_key("links")
        end

        it "limits included to an empty array" do
          expect(properties.fetch("included")).to eq("type" => "array", "maxItems" => 0)
        end
      end
    end

    context "when the document is Document::Collection" do
      let(:document_class) { JsonApiKit::Document::Collection }

      before { ref }

      context "when the resource is addressable" do
        let(:resource) { topic_resource }
        let(:schema) { schemas.fetch("TopicsCollectionDocument") }

        it "returns a reference to TopicsCollectionDocument" do
          is_expected.to eq("$ref" => "#/components/schemas/TopicsCollectionDocument")
        end

        it "defines data as an array of topic resources" do
          expect(properties.fetch("data")).to eq(
            "type" => "array",
            "items" => {
              "$ref" => "#/components/schemas/TopicsResource",
            },
          )
        end

        it "defines a self link and nullable pagination links" do
          expect(links).to eq(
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

      context "when the resource is not addressable" do
        let(:resource) { report_resource }
        let(:schema) { schemas.fetch("EphemeralReportsCollectionDocument") }

        it "includes the self link and pagination links" do
          expect(links.keys).to contain_exactly("self", "prev", "next")
        end
      end
    end

    context "when the document is Document::RelatedResource" do
      let(:document_class) { JsonApiKit::Document::RelatedResource }

      before { ref }

      context "when the resource is addressable" do
        let(:resource) { author_resource }
        let(:schema) { schemas.fetch("UsersRelatedDocument") }

        it "returns a reference to UsersRelatedDocument" do
          is_expected.to eq("$ref" => "#/components/schemas/UsersRelatedDocument")
        end

        it "allows a user resource or null for data" do
          expect(properties.fetch("data")).to eq(
            "oneOf" => [{ "$ref" => "#/components/schemas/UsersResource" }, { "type" => "null" }],
          )
        end

        it "requires links alongside data and included" do
          expect(schema.fetch("required")).to contain_exactly("data", "included", "links")
        end
      end

      context "when the resource is not addressable" do
        let(:resource) { report_resource }
        let(:schema) { schemas.fetch("EphemeralReportsRelatedDocument") }

        it "includes only the self link" do
          expect(links.keys).to contain_exactly("self")
        end
      end
    end

    context "when the document is Document::Relationship" do
      let(:document_class) { JsonApiKit::Document::Relationship }
      let(:resource) { topic_resource }
      let(:schema) { schemas.fetch("TopicsToManyLinkageDocument") }

      before { ref }

      it "returns a reference to TopicsToManyLinkageDocument" do
        is_expected.to eq("$ref" => "#/components/schemas/TopicsToManyLinkageDocument")
      end

      it "defines data as an array of topic identifiers" do
        expect(properties.fetch("data")).to eq(
          "type" => "array",
          "items" => {
            "$ref" => "#/components/schemas/TopicsIdentifier",
          },
        )
      end

      it "limits included to an empty array" do
        expect(properties.fetch("included")).to eq("type" => "array", "maxItems" => 0)
      end

      it "includes the self link and pagination links" do
        expect(links.keys).to contain_exactly("self", "prev", "next")
      end
    end

    context "when the document is Document::Relationship::ToOne" do
      let(:document_class) { JsonApiKit::Document::Relationship::ToOne }
      let(:resource) { topic_resource }
      let(:schema) { schemas.fetch("TopicsToOneLinkageDocument") }

      before { ref }

      it "returns a reference to TopicsToOneLinkageDocument" do
        is_expected.to eq("$ref" => "#/components/schemas/TopicsToOneLinkageDocument")
      end

      it "allows a topic identifier or null for data" do
        expect(properties.fetch("data")).to eq(
          "oneOf" => [{ "$ref" => "#/components/schemas/TopicsIdentifier" }, { "type" => "null" }],
        )
      end

      it "limits included to an empty array" do
        expect(properties.fetch("included")).to eq("type" => "array", "maxItems" => 0)
      end
    end
  end
end
