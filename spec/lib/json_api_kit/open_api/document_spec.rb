# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Document do
  subject(:document) { described_class.new(endpoints:, version:).to_h }

  let(:version) { JsonApiKit::Timeline.current }
  let(:topic_resource) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string, writable: true
    end
  end
  let(:controller) do
    owner = topic_resource
    Class.new(JsonApiKit::BaseController) do
      resource owner

      def create = head(:created)

      def destroy = head(:no_content)
    end
  end
  let(:list_endpoint) do
    JsonApiKit::Endpoint.new(
      path: JsonApiKit::Endpoint::Path.new("/api/topics"),
      http_method: JsonApiKit::HttpMethod::GET,
      controller:,
      action_name: "index",
      operation: JsonApiKit::Operation::Collection.new(resource: topic_resource),
    )
  end
  let(:create_endpoint) do
    JsonApiKit::Endpoint.new(
      path: JsonApiKit::Endpoint::Path.new("/api/topics"),
      http_method: JsonApiKit::HttpMethod::POST,
      controller:,
      action_name: "create",
      operation: JsonApiKit::Operation::Create.new(resource: topic_resource),
    )
  end
  let(:show_endpoint) do
    JsonApiKit::Endpoint.new(
      path: JsonApiKit::Endpoint::Path.new("/api/topics/:id"),
      http_method: JsonApiKit::HttpMethod::GET,
      controller:,
      action_name: "show",
      operation: JsonApiKit::Operation::Individual.new(resource: topic_resource),
    )
  end
  let(:endpoints) { [show_endpoint, create_endpoint, list_endpoint] }
  let(:reversed_document) { described_class.new(endpoints: endpoints.reverse, version:).to_h }

  describe "#to_h" do
    it "produces a valid deterministic OpenAPI 3.1.2 document regardless of endpoint order",
       :aggregate_failures do
      expect(document.fetch("openapi")).to eq("3.1.2")
      expect(document.fetch("info")).to eq(
        "title" => "Discourse JSON:API",
        "version" => version.to_s,
      )
      expect(document.fetch("paths").keys).to eq(%w[/api/topics /api/topics/{id}])
      expect(document.dig("paths", "/api/topics").keys).to eq(%w[get post])
      expect(JSON.generate(document)).to eq(JSON.generate(reversed_document))
      expect(document).to eq(JSON.parse(JSON.generate(document)))
      expect(JSONSchemer.openapi(document).validate.to_a).to be_empty
    end

    context "when two endpoints duplicate the same HTTP method and path template" do
      let(:other_controller) do
        owner = topic_resource
        Class.new(JsonApiKit::BaseController) { resource owner }
      end
      let(:duplicate_endpoint) do
        JsonApiKit::Endpoint.new(
          path: JsonApiKit::Endpoint::Path.new("/api/topics/:id"),
          http_method: JsonApiKit::HttpMethod::GET,
          controller: other_controller,
          action_name: "show",
          operation: JsonApiKit::Operation::Individual.new(resource: topic_resource),
        )
      end
      let(:endpoints) { [show_endpoint, duplicate_endpoint] }

      it "raises Collision naming the duplicate endpoint" do
        expect { document }.to raise_error(
          described_class::Collision,
          %r{duplicate endpoint for GET /api/topics/\{id\}},
        )
      end
    end

    context "when two endpoints share a path shape with different placeholder names" do
      let(:delete_endpoint) do
        JsonApiKit::Endpoint.new(
          path: JsonApiKit::Endpoint::Path.new("/api/topics/:topic_id"),
          http_method: JsonApiKit::HttpMethod::DELETE,
          controller:,
          action_name: "destroy",
          operation: JsonApiKit::Operation::Delete.new(resource: topic_resource),
        )
      end
      let(:endpoints) { [show_endpoint, delete_endpoint] }

      it "raises Collision naming both conflicting templates" do
        expect { document }.to raise_error(
          described_class::Collision,
          %r{conflicting path templates.*/api/topics/:id.*/api/topics/:topic_id},
        )
      end
    end

    context "when rendering a historical edition with pure renames" do
      let(:version) { JsonApiKit::Timeline::FIRST_RELEASE }
      let(:rename_change) do
        Class
          .new(JsonApiKit::VersionChange) do
            renamed_type from: :discussions, to: :topics
            resource(:topics) { renamed_attribute from: :heading, to: :title }
          end
          .new(__FILE__)
      end

      before do
        allow(JsonApiKit::VersionChanges.core).to receive(:after).with(version).and_return(
          [rename_change],
        )
      end

      it "translates wire type and attribute names into a valid OpenAPI document",
         :aggregate_failures do
        expect(document.dig("components", "schemas")).to include("DiscussionsResource")
        expect(
          document.dig(
            "components",
            "schemas",
            "DiscussionsResource",
            "properties",
            "attributes",
            "properties",
          ),
        ).to include("heading" => { "type" => "string" })
        expect(JSONSchemer.openapi(document).validate.to_a).to be_empty
      end
    end

    context "when rendering a historical edition containing a converter" do
      let(:version) { JsonApiKit::Timeline::FIRST_RELEASE }
      let(:converting_change) do
        Class
          .new(JsonApiKit::VersionChange) do
            resource :topics do
              renamed_attribute from: :heading,
                                to: :title,
                                up: :upcase.to_proc,
                                down: :downcase.to_proc
            end
          end
          .new(__FILE__)
      end

      before do
        allow(JsonApiKit::VersionChanges.core).to receive(:after).with(version).and_return(
          [converting_change],
        )
      end

      it "propagates Surface::UnsupportedEdition" do
        expect { document }.to raise_error(JsonApiKit::Resource::Surface::UnsupportedEdition)
      end
    end
  end
end
