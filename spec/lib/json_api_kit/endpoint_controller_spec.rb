# frozen_string_literal: true

RSpec.describe JsonApiKit::EndpointController do
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
    end
  end
  let(:controller) do
    owner_resource = resource_class
    Class.new(JsonApiKit::BaseController) do
      resource owner_resource
      transition_action :restore

      def restore = head(:ok)
    end
  end

  describe ".endpoints_for" do
    subject(:endpoints) { controller.endpoints_for(path:, http_method:, action_name:) }

    let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/restore") }
    let(:action_name) { "restore" }
    let(:http_method) { "POST" }

    it "returns an Endpoint with the resolved operation" do
      expect(endpoints).to eq(
        [
          JsonApiKit::Endpoint.new(
            path:,
            http_method: JsonApiKit::HttpMethod::POST,
            controller:,
            action_name: "restore",
            operation: JsonApiKit::Operation::Transition.new(resource: resource_class),
          ),
        ],
      )
    end

    context "when the HTTP method is incompatible with the operation" do
      let(:http_method) { "GET" }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(described_class::UnsupportedRoute, /Transition.*GET/)
      end
    end

    context "when the action is not defined on the controller" do
      let(:action_name) { "missing" }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(described_class::UnsupportedRoute, /missing/)
      end
    end

    context "when the controller declares no resource" do
      let(:controller) { Class.new(JsonApiKit::BaseController) { def restore = head(:ok) } }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(described_class::UnsupportedRoute, /resource/)
      end
    end

    context "when a direct EndpointController subclass does not implement operation_for" do
      let(:controller) do
        owner_resource = resource_class
        Class.new(described_class) do
          resource owner_resource

          def restore = head(:ok)
        end
      end

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(described_class::UnsupportedRoute, /operation_for/)
      end
    end
  end
end
