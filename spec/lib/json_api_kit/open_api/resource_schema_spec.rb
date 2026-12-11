# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::ResourceSchema do
  let(:resource_schema) { described_class.new(resource_class, components:) }
  let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }
  let(:member_resource) do
    Class.new(JsonApiKit::Resource) do
      model User
      type :users
      attribute :username, :string
    end
  end
  let(:resource_class) do
    members = member_resource
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :discussion_topics
      attribute :topic_title, :string
      attribute :summary, :string, nullable: true
      has_one :author, resource: members
      has_many :reviewers, resource: members
    end
  end

  describe "#resource_ref" do
    subject(:ref) { resource_schema.resource_ref }

    let(:schema) { components.to_h.dig("schemas", "DiscussionTopicsResource") }
    let(:properties) { schema.fetch("properties") }
    let(:relationships) { properties.dig("relationships", "properties") }
    let(:author) { relationships.fetch("author") }
    let(:author_properties) { author.fetch("properties") }

    context "when the resource is addressable" do
      let(:page_meta) { components.to_h.dig("schemas", "PageMeta") }
      let(:reviewers) { relationships.dig("reviewers", "properties") }
      let(:reviewer_links) { reviewers.fetch("links") }

      before { ref }

      it "returns a reference to DiscussionTopicsResource" do
        is_expected.to eq("$ref" => "#/components/schemas/DiscussionTopicsResource")
      end

      it "requires links alongside type and id" do
        expect(schema).to include(
          "type" => "object",
          "additionalProperties" => false,
          "required" => contain_exactly("type", "id", "links"),
        )
      end

      it "limits the resource type to discussionTopics" do
        expect(properties.fetch("type")).to eq("type" => "string", "const" => "discussionTopics")
      end

      it "defines the declared attributes with their wire names and types" do
        expect(properties.fetch("attributes")).to eq(
          "type" => "object",
          "additionalProperties" => false,
          "properties" => {
            "summary" => {
              "type" => %w[string null],
            },
            "topicTitle" => {
              "type" => "string",
            },
          },
        )
      end

      it "requires a self link" do
        expect(properties.fetch("links")).to eq(
          "type" => "object",
          "additionalProperties" => false,
          "required" => ["self"],
          "properties" => {
            "self" => {
              "type" => "string",
            },
          },
        )
      end

      it "references PageMeta for meta" do
        expect(properties.fetch("meta")).to eq("$ref" => "#/components/schemas/PageMeta")
      end

      it "requires a page cursor in PageMeta" do
        expect(page_meta).to eq(
          "type" => "object",
          "additionalProperties" => false,
          "required" => ["page"],
          "properties" => {
            "page" => {
              "type" => "object",
              "additionalProperties" => false,
              "required" => ["cursor"],
              "properties" => {
                "cursor" => {
                  "type" => "string",
                },
              },
            },
          },
        )
      end

      it "requires data and links for the author" do
        expect(author).to include(
          "type" => "object",
          "additionalProperties" => false,
          "required" => contain_exactly("data", "links"),
        )
      end

      it "allows a user identifier or null for the author" do
        expect(author_properties.fetch("data")).to eq(
          "oneOf" => [{ "$ref" => "#/components/schemas/UsersIdentifier" }, { "type" => "null" }],
        )
      end

      it "requires self and related links for the author" do
        expect(author_properties.fetch("links")).to match(
          "type" => "object",
          "additionalProperties" => false,
          "required" => contain_exactly("self", "related"),
          "properties" => {
            "self" => {
              "type" => "string",
            },
            "related" => {
              "type" => "string",
            },
          },
        )
      end

      it "defines reviewers as an array of user identifiers" do
        expect(reviewers.fetch("data")).to eq(
          "type" => "array",
          "items" => {
            "$ref" => "#/components/schemas/UsersIdentifier",
          },
        )
      end

      it "requires only self and related links for reviewers" do
        expect(reviewer_links.fetch("required")).to contain_exactly("self", "related")
      end

      it "allows null for the reviewer pagination links" do
        expect(reviewer_links.fetch("properties")).to include(
          "prev" => {
            "type" => %w[string null],
          },
          "next" => {
            "type" => %w[string null],
          },
        )
      end

      context "when the resource declares no fields" do
        let(:resource_class) do
          Class.new(JsonApiKit::Resource) do
            model Topic
            type :discussion_topics
          end
        end

        it "omits attributes and relationships" do
          expect(properties.keys).to contain_exactly("type", "id", "links", "meta")
        end
      end

      context "when the relationship target is not addressable" do
        let(:member_resource) { Class.new(super()) { addressable false } }

        it "requires links for the author" do
          expect(author.fetch("required")).to contain_exactly("data", "links")
        end

        it "defines links for the author" do
          expect(author_properties).to have_key("links")
        end
      end
    end

    context "when the resource is not addressable" do
      let(:resource_class) { Class.new(super()) { addressable false } }

      before { ref }

      it "requires only type and id" do
        expect(schema.fetch("required")).to contain_exactly("type", "id")
      end

      it "omits resource links" do
        expect(properties).not_to have_key("links")
      end

      it "requires only data for the author" do
        expect(author.fetch("required")).to contain_exactly("data")
      end

      it "omits links for the author" do
        expect(author_properties).not_to have_key("links")
      end
    end
  end

  describe "#identifier_ref" do
    subject(:ref) { resource_schema.identifier_ref }

    let(:schema) { components.to_h.dig("schemas", "DiscussionTopicsIdentifier") }

    before { ref }

    it "returns a reference to DiscussionTopicsIdentifier" do
      is_expected.to eq("$ref" => "#/components/schemas/DiscussionTopicsIdentifier")
    end

    it "registers a strict resource identifier schema" do
      expect(schema).to match(
        "type" => "object",
        "additionalProperties" => false,
        "required" => contain_exactly("type", "id"),
        "properties" => {
          "type" => {
            "type" => "string",
            "const" => "discussionTopics",
          },
          "id" => {
            "type" => "string",
          },
          "meta" => {
            "$ref" => "#/components/schemas/PageMeta",
          },
        },
      )
    end
  end
end
