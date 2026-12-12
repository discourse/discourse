# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Operation do
  subject(:operation_object) { described_class.new(endpoint, components:, version:).to_h }

  let(:version) { JsonApiKit::Timeline.current }
  let(:components) do
    JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.for(version))
  end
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
      has_many :groups, resource: groups, writable: true
    end
  end
  let(:controller) do
    owner = topic_resource
    Class.new(JsonApiKit::BaseController) { resource owner }
  end
  let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics") }
  let(:http_method) { JsonApiKit::HttpMethod::POST }
  let(:action_name) { "create" }
  let(:operation) { JsonApiKit::Operation::Create.new(resource: topic_resource) }
  let(:endpoint) do
    JsonApiKit::Endpoint.new(path:, http_method:, controller:, action_name:, operation:)
  end

  describe "#to_h" do
    context "with Operation::Create on an addressable resource" do
      it "emits required requestBody, 201 with Location and Api-Version, and error responses",
         :aggregate_failures do
        expect(operation_object.fetch("requestBody")).to eq(
          "required" => true,
          "content" => {
            JsonApiKit::MediaType::JSON_API => {
              "schema" => {
                "$ref" => "#/components/schemas/TopicsCreateRequest",
              },
            },
          },
        )
        expect(operation_object.dig("responses", "201")).to eq(
          "description" => "Created",
          "headers" => {
            "Api-Version" => {
              "$ref" => "#/components/headers/ApiVersion",
            },
            "Location" => {
              "$ref" => "#/components/headers/Location",
            },
          },
          "content" => {
            JsonApiKit::MediaType::JSON_API => {
              "schema" => {
                "$ref" => "#/components/schemas/TopicsDocument",
              },
            },
          },
        )
        expect(operation_object.fetch("responses").keys).to include(
          "400",
          "401",
          "403",
          "404",
          "406",
          "409",
          "415",
          "422",
          "429",
          "500",
        )
      end
    end

    context "when creating an unaddressable resource" do
      let(:topic_resource) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :ephemeral_reports
          addressable false
          attribute :duration, :float, writable: true
        end
      end

      it "omits the Location response header on 201" do
        expect(operation_object.dig("responses", "201", "headers")).to eq(
          "Api-Version" => {
            "$ref" => "#/components/headers/ApiVersion",
          },
        )
      end
    end

    context "with Operation::Delete" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id") }
      let(:http_method) { JsonApiKit::HttpMethod::DELETE }
      let(:action_name) { "destroy" }
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "omits requestBody and emits 204 without content", :aggregate_failures do
        expect(operation_object).not_to have_key("requestBody")
        expect(operation_object.dig("responses", "204")).to eq(
          "description" => "No Content",
          "headers" => {
            "Api-Version" => {
              "$ref" => "#/components/headers/ApiVersion",
            },
          },
        )
      end
    end

    context "with Operation::LinkageWrite" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/groups") }
      let(:http_method) { JsonApiKit::HttpMethod::PATCH }
      let(:action_name) { "update" }
      let(:operation) do
        JsonApiKit::Operation::LinkageWrite.new(
          resource: topic_resource,
          relationship: topic_resource.relationship("groups"),
        )
      end

      it "emits both 200 and 204 success responses and linkage requestBody", :aggregate_failures do
        expect(
          operation_object.dig("requestBody", "content", JsonApiKit::MediaType::JSON_API),
        ).to eq("schema" => { "$ref" => "#/components/schemas/GroupsToManyLinkageRequest" })
        expect(operation_object.fetch("responses")).to include("200", "204")
        expect(
          operation_object.dig("responses", "200", "content", JsonApiKit::MediaType::JSON_API),
        ).to eq("schema" => { "$ref" => "#/components/schemas/GroupsToManyLinkageDocument" })
      end
    end
  end
end
