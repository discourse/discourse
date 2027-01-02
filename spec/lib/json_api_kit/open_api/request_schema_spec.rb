# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::RequestSchema do
  describe "#ref" do
    subject(:ref) { described_class.new(operation, components:).ref }

    let(:edition) { JsonApiKit::Edition.current }
    let(:components) { JsonApiKit::OpenApi::Components.new(edition:) }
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
    let(:properties) { schema.fetch("properties") }
    let(:data_schema) { properties.fetch("data") }
    let(:data_properties) { data_schema.fetch("properties") }

    context "when the operation is Operation::Create" do
      let(:operation) { JsonApiKit::Operation::Create.new(resource: topic_resource) }
      let(:schema) { components.to_h.dig("schemas", "TopicsCreateRequest") }
      let(:attributes) { data_properties.dig("attributes", "properties") }
      let(:relationships) { data_properties.dig("relationships", "properties") }
      let(:groups_data) { relationships.dig("groups", "properties", "data") }
      let(:owner_data) { relationships.dig("owner", "properties", "data") }
      let(:group_identifier) do
        {
          "type" => "object",
          "required" => contain_exactly("type", "id"),
          "properties" => {
            "type" => {
              "type" => "string",
              "const" => "groups",
            },
            "id" => {
              "type" => "string",
            },
          },
        }
      end
      let(:validator) do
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
      let(:payload) { { "data" => { "type" => "topics" } } }
      let(:payload_with_id) { payload.deep_merge("data" => { "id" => "1" }) }
      let(:payload_with_null_id) { payload.deep_merge("data" => { "id" => nil }) }
      let(:payload_with_errors) { payload.merge("errors" => []) }

      before { ref }

      def payload_with_attributes(attributes)
        payload.deep_merge("data" => { "attributes" => attributes })
      end

      it "returns a reference to TopicsCreateRequest" do
        is_expected.to eq("$ref" => "#/components/schemas/TopicsCreateRequest")
      end

      it "accepts a create request with only the resource type" do
        expect(validator).to be_valid(payload)
      end

      it "rejects a client-supplied id" do
        expect(validator).not_to be_valid(payload_with_id)
      end

      it "rejects a null id" do
        expect(validator).not_to be_valid(payload_with_null_id)
      end

      it "rejects errors alongside data" do
        expect(validator).not_to be_valid(payload_with_errors)
      end

      it "rejects ownerId in attributes" do
        expect(validator).not_to be_valid(payload_with_attributes("ownerId" => "1"))
      end

      it "rejects groupIds in attributes" do
        expect(validator).not_to be_valid(payload_with_attributes("groupIds" => ["1"]))
      end

      it "allows null for writable attributes" do
        expect(attributes).to include(
          "tags" => {
            "type" => %w[array null],
            "items" => {
              "type" => "string",
            },
          },
          "title" => {
            "type" => %w[string null],
          },
        )
      end

      it "limits relationships to declared properties" do
        expect(data_properties.fetch("relationships")).to include(
          "type" => "object",
          "additionalProperties" => false,
        )
      end

      it "defines an array of group identifiers inline" do
        expect(groups_data).to match("type" => "array", "items" => group_identifier)
      end

      it "defines the nullable owner identifier inline" do
        expect(owner_data).to match("oneOf" => [group_identifier, { "type" => "null" }])
      end

      context "when the resource declares a read-only relationship" do
        let(:topic_resource) do
          groups = group_resource
          Class.new(super()) { has_one :creator, resource: groups }
        end

        it "rejects creatorId in attributes" do
          expect(validator).not_to be_valid(payload_with_attributes("creatorId" => "1"))
        end
      end

      context "when the edition uses historical member names" do
        let(:edition) { JsonApiKit::Edition.new([rename_change]) }
        let(:rename_change) do
          Class
            .new(JsonApiKit::VersionChange) do
              resource(:topics) do
                renamed_attribute from: :heading, to: :title
                renamed_relationship from: :author, to: :owner
              end
            end
            .new(__FILE__)
        end

        it "orders attributes by their historical names" do
          expect(attributes.keys).to eq(%w[groupIds heading ownerId tags])
        end

        it "orders relationships by their historical names" do
          expect(relationships.keys).to eq(%w[author groups])
        end
      end

      context "when the resource has no writable attributes or relationships" do
        let(:operation) { JsonApiKit::Operation::Create.new(resource: group_resource) }
        let(:schema) { components.to_h.dig("schemas", "GroupsCreateRequest") }

        it "defines attributes as an object" do
          expect(data_properties.fetch("attributes")).to eq("type" => "object")
        end

        it "defines no relationship properties" do
          expect(relationships).to be_empty
        end
      end
    end

    context "when the operation is Operation::Update" do
      let(:operation) { JsonApiKit::Operation::Update.new(resource: topic_resource) }
      let(:schema) { components.to_h.dig("schemas", "TopicsUpdateRequest") }

      before { ref }

      it "returns a reference to TopicsUpdateRequest" do
        is_expected.to eq("$ref" => "#/components/schemas/TopicsUpdateRequest")
      end

      it "requires type and id" do
        expect(data_schema.fetch("required")).to contain_exactly("type", "id")
      end

      it "defines id as a string" do
        expect(data_properties.fetch("id")).to eq("type" => "string")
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

      before { ref }

      it "returns a reference to GroupsToManyLinkageRequest" do
        is_expected.to eq("$ref" => "#/components/schemas/GroupsToManyLinkageRequest")
      end

      it "defines data as an array" do
        expect(data_schema).to include("type" => "array")
      end

      it "forbids errors" do
        expect(properties.fetch("errors")).to be(false)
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

      before { ref }

      it "returns a reference to GroupsToOneLinkageRequest" do
        is_expected.to eq("$ref" => "#/components/schemas/GroupsToOneLinkageRequest")
      end

      it "allows null for data" do
        expect(data_schema.fetch("oneOf")).to include({ "type" => "null" })
      end

      it "forbids errors" do
        expect(properties.fetch("errors")).to be(false)
      end
    end

    context "when the operation is Operation::Delete" do
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "returns no reference" do
        is_expected.to be_nil
      end
    end
  end
end
