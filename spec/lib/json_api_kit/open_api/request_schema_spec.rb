# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::RequestSchema do
  subject(:request_schema) { described_class.new(operation, components:) }

  let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }
  let(:group_resource) do
    Class.new(JsonApiKit::Resource) do
      model Group
      type :groups
      attribute :name, :string
    end
  end
  let(:topic_resource) do
    groups = group_resource
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string, writable: true
      attribute :views, :integer
      attribute :tags, :array, element_type: :string, writable: true
      has_many :groups, resource: groups, writable: true
      has_one :owner, resource: groups, writable: true
    end
  end

  describe "#ref" do
    subject(:ref) { request_schema.ref }

    context "when the operation is Operation::Create" do
      let(:operation) { JsonApiKit::Operation::Create.new(resource: topic_resource) }
      let(:schema) { components.to_h.dig("schemas", "TopicsCreateRequest") }
      let(:validator) do
        ref
        JSONSchemer.openapi(
          {
            "openapi" => "3.1.2",
            "info" => {
              "title" => "Test",
              "version" => "1",
            },
            "paths" => {
            },
            "components" => components.to_h,
          },
        ).schema("TopicsCreateRequest")
      end

      it "forbids id and errors, types writable attributes, and closes writable relationships",
         :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/TopicsCreateRequest")
        expect(schema.dig("properties", "errors")).to be(false)
        expect(schema.dig("properties", "data", "properties", "id")).to be(false)
        expect(schema.dig("properties", "data", "properties", "attributes")).to eq(
          "type" => "object",
          "properties" => {
            "tags" => {
              "type" => %w[array null],
              "items" => {
                "type" => "string",
              },
            },
            "title" => {
              "type" => %w[string null],
            },
          },
        )
        expect(schema.dig("properties", "data", "properties", "relationships")).to include(
          "type" => "object",
          "additionalProperties" => false,
        )
      end

      it "rejects supplied id, null id, and errors alongside data", :aggregate_failures do
        expect(validator.valid?({ "data" => { "type" => "topics" } })).to be(true)
        expect(validator.valid?({ "data" => { "type" => "topics", "id" => "1" } })).to be(false)
        expect(validator.valid?({ "data" => { "type" => "topics", "id" => nil } })).to be(false)
        expect(validator.valid?({ "data" => { "type" => "topics" }, "errors" => [] })).to be(false)
      end
    end

    context "when a resource has no writable attributes" do
      let(:operation) { JsonApiKit::Operation::Create.new(resource: group_resource) }
      let(:schema) { components.to_h.dig("schemas", "GroupsCreateRequest") }

      before { ref }

      it "still requires attributes to be an object when present" do
        expect(schema.dig("properties", "data", "properties", "attributes")).to eq(
          "type" => "object",
        )
      end
    end

    context "when the operation is Operation::Update" do
      let(:operation) { JsonApiKit::Operation::Update.new(resource: topic_resource) }
      let(:schema) { components.to_h.dig("schemas", "TopicsUpdateRequest") }

      it "requires string id alongside type", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/TopicsUpdateRequest")
        expect(schema.dig("properties", "data", "required")).to eq(%w[type id])
        expect(schema.dig("properties", "data", "properties", "id")).to eq("type" => "string")
      end
    end

    context "when the operation is a to-many Operation::LinkageWrite" do
      let(:operation) do
        JsonApiKit::Operation::LinkageWrite.new(
          resource: topic_resource,
          relationship: topic_resource.relationship("groups"),
        )
      end
      let(:schema) { components.to_h.dig("schemas", "GroupsToManyLinkageRequest") }

      it "registers a to-many linkage request schema forbidding errors", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/GroupsToManyLinkageRequest")
        expect(schema.dig("properties", "data", "type")).to eq("array")
        expect(schema.dig("properties", "errors")).to be(false)
      end
    end

    context "when the operation is a to-one Operation::LinkageWrite" do
      let(:operation) do
        JsonApiKit::Operation::LinkageWrite.new(
          resource: topic_resource,
          relationship: topic_resource.relationship("owner"),
        )
      end
      let(:schema) { components.to_h.dig("schemas", "GroupsToOneLinkageRequest") }

      it "registers a nullable to-one linkage request schema", :aggregate_failures do
        expect(ref).to eq("$ref" => "#/components/schemas/GroupsToOneLinkageRequest")
        expect(schema.dig("properties", "data", "oneOf")).to include({ "type" => "null" })
        expect(schema.dig("properties", "errors")).to be(false)
      end
    end

    context "when the operation is Operation::Delete" do
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it { is_expected.to be_nil }
    end

    context "when the operation has an unsupported body class" do
      let(:operation) { instance_double(JsonApiKit::Operation, body: Class.new) }

      it "raises ArgumentError" do
        expect { ref }.to raise_error(ArgumentError, /unsupported request body/)
      end
    end
  end
end
