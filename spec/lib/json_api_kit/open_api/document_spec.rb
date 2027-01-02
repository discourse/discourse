# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Document do
  describe "#to_h" do
    subject(:document) { generator.to_h }

    let(:generator) { described_class.new(endpoints:, version:) }
    let(:version) { JsonApiKit::ApiVersion.parse("2026-09-01") }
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
    let(:index) { endpoint("/api/topics", :get, "index", JsonApiKit::Operation::Collection) }
    let(:show) { endpoint("/api/topics/:id", :get, "show", JsonApiKit::Operation::Individual) }
    let(:create) do
      index.with(
        http_method: JsonApiKit::HttpMethod::POST,
        action_name: "create",
        operation: JsonApiKit::Operation::Create.new(resource: topic_resource),
      )
    end
    let(:endpoints) { [show, create, index] }

    def endpoint(path, method, action_name, operation_class)
      JsonApiKit::Endpoint.new(
        path: JsonApiKit::Endpoint::Path.new(path),
        http_method: JsonApiKit::HttpMethod.for(method),
        controller:,
        action_name:,
        operation: operation_class.new(resource: topic_resource),
      )
    end

    it "declares OpenAPI version 3.1.2" do
      expect(document.fetch("openapi")).to eq("3.1.2")
    end

    it "includes the API title and version in info" do
      expect(document.fetch("info")).to eq(
        "title" => "Discourse JSON:API",
        "version" => version.to_s,
      )
    end

    it "produces a valid OpenAPI 3.1.2 document" do
      expect(JSONSchemer.openapi(document).validate.to_a).to be_empty
    end

    context "when a caller changes a path and a component" do
      let(:expected_document) { described_class.new(endpoints:, version:).to_h }

      before do
        document.dig("paths", "/api/topics").clear
        document.dig("components", "schemas", "TopicsResource").clear
      end

      it "returns the original document on the next call" do
        expect(generator.to_h).to eq(expected_document)
      end
    end

    context "when a caller specifies an API version" do
      before do
        allow(JsonApiKit::Edition).to receive(:for).and_call_original
        document
      end

      it "resolves the edition for that version" do
        expect(JsonApiKit::Edition).to have_received(:for).with(version)
      end
    end
  end
end
