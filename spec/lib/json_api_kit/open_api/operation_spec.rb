# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Operation do
  let(:open_api_operation) { described_class.new(endpoint, components:, version:) }
  let(:version) { JsonApiKit::Timeline.current }
  let(:components) do
    JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.for(version))
  end
  let(:topic_resource) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string, writable: true
    end
  end
  let(:controller) do
    owner = topic_resource
    Class.new(JsonApiKit::BaseController) { resource owner }
  end
  let(:path) { JsonApiKit::Endpoint::Path.new("/api/groups/:group_id/topics/:id") }
  let(:http_method) { JsonApiKit::HttpMethod::GET }
  let(:action_name) { "show" }
  let(:operation) { JsonApiKit::Operation::Individual.new(resource: topic_resource) }
  let(:endpoint) do
    JsonApiKit::Endpoint.new(path:, http_method:, controller:, action_name:, operation:)
  end

  describe "#path_shape" do
    subject(:path_shape) { open_api_operation.path_shape }

    it "replaces each path parameter with empty braces" do
      is_expected.to eq("/api/groups/{}/topics/{}")
    end
  end

  describe "#path_template" do
    subject(:path_template) { open_api_operation.path_template }

    it "encloses each parameter name in braces" do
      is_expected.to eq("/api/groups/{group_id}/topics/{id}")
    end
  end

  describe "#method_key" do
    subject(:method_key) { open_api_operation.method_key }

    it "returns the HTTP method in lowercase" do
      is_expected.to eq("get")
    end
  end

  describe "#source" do
    subject(:source) { open_api_operation.source }

    it "identifies the route and controller action" do
      is_expected.to eq("GET /api/groups/:group_id/topics/:id (#{controller}#show)")
    end
  end

  describe "#to_h" do
    subject(:operation_object) { open_api_operation.to_h }

    context "when the operation creates a resource" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics") }
      let(:http_method) { JsonApiKit::HttpMethod::POST }
      let(:action_name) { "create" }
      let(:operation) { JsonApiKit::Operation::Create.new(resource: topic_resource) }

      it "includes the parameters" do
        expect(operation_object.fetch("parameters")).not_to be_empty
      end

      it "requires a JSON:API request body with the create schema" do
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
      end

      it "includes the responses" do
        expect(operation_object.fetch("responses")).not_to be_empty
      end
    end

    context "when the operation deletes a resource" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id") }
      let(:http_method) { JsonApiKit::HttpMethod::DELETE }
      let(:action_name) { "destroy" }
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "omits the request body" do
        expect(operation_object).not_to have_key("requestBody")
      end
    end
  end
end
