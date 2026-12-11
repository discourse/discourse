# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::ResourceSchema do
  subject(:resource_schema) { described_class.new(resource_class, components:) }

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

    it "registers a strict resource schema requiring links when addressable", :aggregate_failures do
      expect(ref).to eq("$ref" => "#/components/schemas/DiscussionTopicsResource")
      expect(schema).to include(
        "type" => "object",
        "additionalProperties" => false,
        "required" => %w[type id links],
      )
      expect(schema.dig("properties", "type")).to eq(
        "type" => "string",
        "const" => "discussionTopics",
      )
      expect(schema.dig("properties", "attributes")).to eq(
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
      expect(schema.dig("properties", "links")).to eq(
        "type" => "object",
        "additionalProperties" => false,
        "required" => ["self"],
        "properties" => {
          "self" => {
            "type" => "string",
          },
        },
      )
      expect(schema.dig("properties", "meta")).to eq("$ref" => "#/components/schemas/PageMeta")
      expect(schema.dig("properties", "relationships", "properties", "author")).to eq(
        "type" => "object",
        "additionalProperties" => false,
        "required" => %w[data links],
        "properties" => {
          "data" => {
            "oneOf" => [{ "$ref" => "#/components/schemas/UsersIdentifier" }, { "type" => "null" }],
          },
          "links" => {
            "type" => "object",
            "additionalProperties" => false,
            "required" => %w[self related],
            "properties" => {
              "self" => {
                "type" => "string",
              },
              "related" => {
                "type" => "string",
              },
            },
          },
        },
      )
      expect(
        schema.dig("properties", "relationships", "properties", "reviewers", "properties", "links"),
      ).to include(
        "properties" =>
          a_hash_including(
            "prev" => {
              "type" => %w[string null],
            },
            "next" => {
              "type" => %w[string null],
            },
          ),
      )
    end

    context "when the resource is not addressable" do
      let(:resource_class) do
        members = member_resource
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :ephemeral_reports
          addressable false
          attribute :duration, :float
          has_one :author, resource: members
        end
      end
      let(:schema) { components.to_h.dig("schemas", "EphemeralReportsResource") }

      before { ref }

      it "omits resource and relationship links", :aggregate_failures do
        expect(schema.fetch("required")).to eq(%w[type id])
        expect(schema.fetch("properties")).not_to have_key("links")
        expect(schema.dig("properties", "relationships", "properties", "author")).to include(
          "required" => ["data"],
        )
        expect(
          schema.dig("properties", "relationships", "properties", "author", "properties"),
        ).not_to have_key("links")
      end
    end

    context "when an attribute has no declared type" do
      let(:resource_class) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :untyped_topics
          attribute :title
        end
      end

      it "raises TypeSchema::Unregistered naming the resource and attribute" do
        expect { ref }.to raise_error(
          JsonApiKit::OpenApi::TypeSchema::Unregistered,
          /#{Regexp.escape(resource_class.to_s)}#title/,
        )
      end
    end
  end

  describe "#identifier_ref" do
    subject(:ref) { resource_schema.identifier_ref }

    let(:schema) { components.to_h.dig("schemas", "DiscussionTopicsIdentifier") }

    it "registers a strict resource identifier schema", :aggregate_failures do
      expect(ref).to eq("$ref" => "#/components/schemas/DiscussionTopicsIdentifier")
      expect(schema).to eq(
        "type" => "object",
        "additionalProperties" => false,
        "required" => %w[type id],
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
