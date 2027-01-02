# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Paths do
  describe "#to_h" do
    subject(:paths) { described_class.new(endpoints, components:, version:).to_h }

    let(:version) { JsonApiKit::Timeline.current }
    let(:components) do
      JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.for(version))
    end
    let(:topic_resource) do
      Class.new(JsonApiKit::Resource) do
        model Topic
        type :topics
        attribute :title, :string
      end
    end
    let(:controller) do
      owner = topic_resource
      Class.new(JsonApiKit::BaseController) { resource owner }
    end
    let(:index) { endpoint("/topics", :get, "index", JsonApiKit::Operation::Collection) }
    let(:show) { endpoint("/topics/:id", :get, "show", JsonApiKit::Operation::Individual) }
    let(:destroy) { endpoint("/topics/:id", :delete, "destroy", JsonApiKit::Operation::Delete) }
    let(:endpoints) { [destroy, index, show] }

    def endpoint(path, method, action_name, operation_class)
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new(path),
        http_method: JsonApiKit::HttpMethod.for(method),
        controller:,
        action_name:,
        operation: operation_class.new(resource: topic_resource),
      )
    end

    def operation(endpoint)
      JsonApiKit::OpenApi::Operation.new(endpoint, components:, version:).to_h
    end

    it "orders paths by template" do
      expect(paths.keys).to eq(%w[/topics /topics/{id}])
    end

    it "maps each template to its rendered path item" do
      expect(paths).to eq(
        "/topics" => {
          "get" => operation(index),
        },
        "/topics/{id}" => {
          "get" => operation(show),
          "delete" => operation(destroy),
        },
      )
    end

    context "when two templates use different names for the same parameter" do
      let(:conflict) { destroy.with(path: JsonApiKit::Endpoint::Path.new("/topics/:topic_id")) }
      let(:endpoints) { [index, show, conflict] }

      it "raises Document::Collision" do
        expect { paths }.to raise_error(JsonApiKit::OpenApi::Document::Collision)
      end
    end
  end
end
