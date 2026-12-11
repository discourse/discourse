# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Parameters do
  subject(:parameters) { described_class.new(endpoint, components:, version:).to_a }

  let(:version) { JsonApiKit::Timeline.current }
  let(:components) do
    JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.for(version))
  end
  let(:summary_resource) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topic_summaries
      attribute :columns, :array, element_type: :string
      filter(:params) { |scope, _value| scope }
    end
  end
  let(:topic_resource) do
    summaries = summary_resource
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string
      has_one :topic_summary, resource: summaries
      sort :title
      filter(:search) { |scope, _value| scope }
      anchor :title
      page default: 25, max: 100
    end
  end
  let(:controller) do
    owner = topic_resource
    Class.new(JsonApiKit::BaseController) { resource owner }
  end
  let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics") }
  let(:http_method) { JsonApiKit::HttpMethod::GET }
  let(:action_name) { "index" }
  let(:operation) { JsonApiKit::Operation::Collection.new(resource: topic_resource) }
  let(:endpoint) do
    JsonApiKit::Endpoint.new(path:, http_method:, controller:, action_name:, operation:)
  end
  let(:query_params) { parameters.select { it["in"] == "query" } }
  let(:query_names) { query_params.map { it.fetch("name") } }

  describe "#to_a" do
    it "emits Api-Version header and all collection query parameter families",
       :aggregate_failures do
      expect(parameters.first).to eq("$ref" => "#/components/parameters/ApiVersion")
      expect(components.to_h.dig("parameters", "ApiVersion")).to eq(
        "name" => "Api-Version",
        "in" => "header",
        "required" => true,
        "schema" => {
          "type" => "string",
          "format" => "date",
          "examples" => [version.to_s],
        },
      )
      expect(query_names).to eq(
        %w[
          fields[topicSummaries]
          fields[topics]
          filter[search]
          filter[search][]
          filter[topicSummary.params]
          filter[topicSummary.params][]
          include
          page[afterSize]
          page[after]
          page[anchor][title]
          page[beforeSize]
          page[before]
          page[includeAnchor]
          page[itemCursors]
          page[size]
          sort
        ],
      )
      expect(query_params.find { it["name"] == "filter[search]" }).to eq(
        "name" => "filter[search]",
        "in" => "query",
        "schema" => {
          "type" => "string",
        },
      )
      expect(query_params.find { it["name"] == "filter[search][]" }).to eq(
        "name" => "filter[search][]",
        "in" => "query",
        "style" => "form",
        "explode" => true,
        "schema" => {
          "type" => "array",
          "items" => {
            "type" => "string",
          },
          "minItems" => 1,
        },
      )
      expect(query_params.find { it["name"] == "sort" }).to eq(
        "name" => "sort",
        "in" => "query",
        "style" => "form",
        "explode" => false,
        "schema" => {
          "type" => "array",
          "items" => {
            "type" => "string",
            "enum" => %w[title -title],
          },
        },
      )
      expect(query_params.find { it["name"] == "include" }).to eq(
        "name" => "include",
        "in" => "query",
        "style" => "form",
        "explode" => false,
        "schema" => {
          "type" => "array",
          "items" => {
            "type" => "string",
            "enum" => ["topicSummary"],
          },
        },
      )
      expect(query_params.find { it["name"] == "page[size]" }).to include(
        "schema" => {
          "type" => "integer",
          "minimum" => 1,
          "maximum" => 100,
          "default" => 25,
        },
      )
    end

    context "when the resource declares no anchors" do
      let(:topic_resource) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :topics
          attribute :title, :string
        end
      end

      it "omits anchor-window paging parameters" do
        expect(query_names).to eq(
          %w[fields[topics] page[after] page[before] page[itemCursors] page[size]],
        )
      end
    end

    context "when a nested include path exceeds the filter traversal limit" do
      let(:max_depth_path) { Array.new(32, "topicSummary").join(".") }
      let(:too_deep_path) { Array.new(33, "topicSummary").join(".") }

      before do
        surface = components.surface_for(topic_resource)
        allow(surface).to receive(:include_targets).and_return(
          max_depth_path => summary_resource,
          too_deep_path => summary_resource,
        )
      end

      it "omits nested filters beyond the parser depth limit", :aggregate_failures do
        expect(query_names).to include("filter[#{max_depth_path}.params]")
        expect(query_names).not_to include("filter[#{too_deep_path}.params]")
      end
    end

    context "when the operation is Operation::Individual" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id") }
      let(:action_name) { "show" }
      let(:operation) { JsonApiKit::Operation::Individual.new(resource: topic_resource) }

      it "emits path param, nested filters, and no local filters, sort, or page",
         :aggregate_failures do
        expect(parameters.first).to eq(
          "name" => "id",
          "in" => "path",
          "required" => true,
          "schema" => {
            "type" => "string",
          },
        )
        expect(query_names).to eq(
          %w[
            fields[topicSummaries]
            fields[topics]
            filter[topicSummary.params]
            filter[topicSummary.params][]
            include
          ],
        )
      end
    end

    context "when the operation is Operation::Delete" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id") }
      let(:http_method) { JsonApiKit::HttpMethod::DELETE }
      let(:action_name) { "destroy" }
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "emits only path param and Api-Version header" do
        expect(parameters).to eq(
          [
            {
              "name" => "id",
              "in" => "path",
              "required" => true,
              "schema" => {
                "type" => "string",
              },
            },
            { "$ref" => "#/components/parameters/ApiVersion" },
          ],
        )
      end
    end

    context "when the operation is a to-one Operation::Linkage" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/topic-summary") }
      let(:action_name) { "show" }
      let(:operation) do
        JsonApiKit::Operation::Linkage.new(
          resource: topic_resource,
          relationship: topic_resource.relationship("topic_summary"),
        )
      end

      it "emits fields and local filters for the target resource only" do
        expect(query_names).to eq(%w[fields[topicSummaries] filter[params] filter[params][]])
      end
    end
  end
end
