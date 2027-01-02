# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Parameters do
  describe "#to_a" do
    subject(:parameters) { described_class.new(endpoint, components:, version:).to_a }

    let(:version) { JsonApiKit::Timeline.current }
    let(:edition) { JsonApiKit::Edition.for(version) }
    let(:components) { JsonApiKit::OpenApi::Components.new(edition:) }
    let(:summary_resource) do
      Class.new(JsonApiKit::Resource) do
        model Topic
        type :topic_summaries
        attribute :columns, :array, element_type: :string
        filter(:params) { |scope, _value| scope }
      end
    end
    let(:topic_without_anchors) do
      summaries = summary_resource
      Class.new(JsonApiKit::Resource) do
        model Topic
        type :topics
        attribute :title, :string
        has_one :topic_summary, resource: summaries
        sort :title
        filter(:search) { |scope, _value| scope }
        page default: 25, max: 100
      end
    end
    let(:topic_resource) { Class.new(topic_without_anchors) { anchor :title } }
    let(:controller) do
      owner = topic_resource
      Class.new(JsonApiKit::BaseController) { resource owner }
    end
    let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id") }
    let(:http_method) { JsonApiKit::HttpMethod::GET }
    let(:endpoint) do
      JsonApiKit::Endpoint.new(path:, http_method:, controller:, action_name:, operation:)
    end
    let(:query_params) { parameters.select { it["in"] == "query" } }
    let(:query_names) { query_params.map { it.fetch("name") } }
    let(:api_version_ref) { { "$ref" => "#/components/parameters/ApiVersion" } }
    let(:id_path_parameter) do
      { "name" => "id", "in" => "path", "required" => true, "schema" => { "type" => "string" } }
    end

    context "when the operation lists a collection" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics") }
      let(:action_name) { "index" }
      let(:operation) { JsonApiKit::Operation::Collection.new(resource: topic_resource) }
      let(:api_version) { components.to_h.dig("parameters", "ApiVersion") }
      let(:sort_terms) { query_param("sort").dig("schema", "items", "enum") }

      before { parameters }

      def query_param(name)
        query_params.find { it["name"] == name }
      end

      it "references the Api-Version header" do
        is_expected.to include(api_version_ref)
      end

      it "requires the Api-Version header as a date" do
        expect(api_version).to eq(
          "name" => "Api-Version",
          "in" => "header",
          "required" => true,
          "schema" => {
            "type" => "string",
            "format" => "date",
            "examples" => [version.to_s],
          },
        )
      end

      it "lists the query parameters in alphabetical order" do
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
      end

      it "accepts a string for the search filter" do
        expect(query_param("filter[search]")).to eq(
          "name" => "filter[search]",
          "in" => "query",
          "schema" => {
            "type" => "string",
          },
        )
      end

      it "accepts a nonempty array of strings for the repeated search filter" do
        expect(query_param("filter[search][]")).to eq(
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
      end

      it "lists the sort terms for title" do
        expect(query_param("sort")).to eq(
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
      end

      it "allows topicSummary in include" do
        expect(query_param("include")).to eq(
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
      end

      it "sets the bounds and default for page[size]" do
        expect(query_param("page[size]")).to include(
          "schema" => {
            "type" => "integer",
            "minimum" => 1,
            "maximum" => 100,
            "default" => 25,
          },
        )
      end

      context "when the resource declares multiple sorts" do
        let(:topic_resource) { Class.new(super()) { sort :created_at } }

        it "orders sort terms by field name with ascending first" do
          expect(sort_terms).to eq(%w[createdAt -createdAt title -title])
        end
      end

      context "when the edition uses historical names" do
        let(:edition) { JsonApiKit::Edition.new([rename_change]) }
        let(:rename_change) do
          Class
            .new(JsonApiKit::VersionChange) do
              renamed_type from: :discussions, to: :topics
              resource(:topics) { renamed_attribute from: :heading, to: :title }
            end
            .new(__FILE__)
        end

        it "uses the historical type for the fieldset" do
          expect(query_names).to include("fields[discussions]")
        end

        it "uses the historical attribute name for the anchor" do
          expect(query_names).to include("page[anchor][heading]")
        end

        it "uses the historical attribute name for both sort directions" do
          expect(sort_terms).to eq(%w[heading -heading])
        end
      end

      context "when the resource declares no anchors" do
        let(:topic_resource) { topic_without_anchors }
        let(:page_names) { query_names.select { it.start_with?("page[") } }

        it "lists only the core page parameters" do
          expect(page_names).to contain_exactly(
            "page[after]",
            "page[before]",
            "page[itemCursors]",
            "page[size]",
          )
        end
      end
    end

    context "when the operation is Operation::Individual" do
      let(:action_name) { "show" }
      let(:operation) { JsonApiKit::Operation::Individual.new(resource: topic_resource) }

      it "requires the id path parameter" do
        is_expected.to include(id_path_parameter)
      end

      it "limits query parameters to fieldsets and relationship queries" do
        expect(query_names).to contain_exactly(
          "fields[topicSummaries]",
          "fields[topics]",
          "filter[topicSummary.params]",
          "filter[topicSummary.params][]",
          "include",
        )
      end
    end

    context "when the operation is Operation::Delete" do
      let(:http_method) { JsonApiKit::HttpMethod::DELETE }
      let(:action_name) { "destroy" }
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "requires only the id path parameter and the Api-Version header" do
        is_expected.to contain_exactly(id_path_parameter, api_version_ref)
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

      it "requires the id path parameter" do
        is_expected.to include(id_path_parameter)
      end

      it "lists only the fieldset and local filters for the target resource" do
        expect(query_names).to contain_exactly(
          "fields[topicSummaries]",
          "filter[params]",
          "filter[params][]",
        )
      end
    end
  end
end
