# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Responses do
  describe "#to_h" do
    subject(:responses) { described_class.new(operation, components:).to_h }

    let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }
    let(:group_resource) do
      Class.new(JsonApiKit::Resource) do
        model Group
        type :groups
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
    let(:api_version_header) { { "$ref" => "#/components/headers/ApiVersion" } }
    let(:no_content_response) do
      { "description" => "No Content", "headers" => { "Api-Version" => api_version_header } }
    end

    def document_content(schema)
      {
        JsonApiKit::MediaType::JSON_API => {
          "schema" => {
            "$ref" => "#/components/schemas/#{schema}",
          },
        },
      }
    end

    context "when the operation reads a resource" do
      let(:operation) { JsonApiKit::Operation::Individual.new(resource: topic_resource) }

      it "returns 200 with the resource document and the Api-Version header" do
        expect(responses.fetch("200")).to eq(
          "description" => "OK",
          "headers" => {
            "Api-Version" => api_version_header,
          },
          "content" => document_content("TopicsDocument"),
        )
      end
    end

    context "when the operation creates an addressable resource" do
      let(:operation) { JsonApiKit::Operation::Create.new(resource: topic_resource) }
      let(:standard_error_statuses) { %w[400 401 403 404 406 409 415 422 500] }
      let(:error_response) { { "$ref" => "#/components/responses/Error" } }

      it "returns 201 with the resource document and both headers" do
        expect(responses.fetch("201")).to eq(
          "description" => "Created",
          "headers" => {
            "Api-Version" => api_version_header,
            "Location" => {
              "$ref" => "#/components/headers/Location",
            },
          },
          "content" => document_content("TopicsDocument"),
        )
      end

      it "references Error for the standard error statuses" do
        expect(responses.except("201", "429")).to eq(
          standard_error_statuses.index_with(error_response),
        )
      end

      it "references TooManyRequests for 429" do
        expect(responses.fetch("429")).to eq("$ref" => "#/components/responses/TooManyRequests")
      end

      it "registers the Error response with the ErrorDocument schema" do
        expect { responses }.to change { components.to_h.dig("responses", "Error") }.to(
          "description" => "JSON:API error response",
          "content" => document_content("ErrorDocument"),
        )
      end

      it "registers the TooManyRequests response with the rate limit headers" do
        expect { responses }.to change { components.to_h.dig("responses", "TooManyRequests") }.to(
          "description" => "JSON:API rate limit error response",
          "headers" => {
            "Retry-After" => {
              "$ref" => "#/components/headers/RetryAfter",
            },
            "Discourse-Rate-Limit-Error-Code" => {
              "$ref" => "#/components/headers/RateLimitErrorCode",
            },
          },
          "content" => document_content("ErrorDocument"),
        )
      end

      it "registers ApiVersion as a date string" do
        expect { responses }.to change {
          components.to_h.dig("headers", "ApiVersion", "schema")
        }.to("type" => "string", "format" => "date")
      end

      it "registers Location as a string" do
        expect { responses }.to change { components.to_h.dig("headers", "Location", "schema") }.to(
          "type" => "string",
        )
      end

      it "registers RetryAfter as a nonnegative integer" do
        expect { responses }.to change {
          components.to_h.dig("headers", "RetryAfter", "schema")
        }.to("type" => "integer", "minimum" => 0)
      end

      it "registers RateLimitErrorCode as a string" do
        expect { responses }.to change {
          components.to_h.dig("headers", "RateLimitErrorCode", "schema")
        }.to("type" => "string")
      end
    end

    context "when the operation creates an unaddressable resource" do
      let(:operation) { JsonApiKit::Operation::Create.new(resource: report_resource) }
      let(:report_resource) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :ephemeral_reports
          addressable false
          attribute :duration, :float, writable: true
        end
      end

      it "omits the Location header from the 201 response" do
        expect(responses.fetch("201").fetch("headers")).not_to include("Location")
      end
    end

    context "when the operation deletes a resource" do
      let(:operation) { JsonApiKit::Operation::Delete.new(resource: topic_resource) }

      it "returns 204 without content" do
        expect(responses.fetch("204")).to eq(no_content_response)
      end

      it "registers only the error schemas" do
        expect { responses }.to change { components.to_h["schemas"]&.keys }.to(
          contain_exactly("Error", "ErrorDocument"),
        )
      end
    end

    context "when the operation writes relationship linkage" do
      let(:operation) do
        JsonApiKit::Operation::LinkageWrite.new(
          resource: topic_resource,
          relationship: topic_resource.relationship("groups"),
        )
      end

      it "returns 200 with the linkage document" do
        expect(responses.fetch("200")).to eq(
          "description" => "OK",
          "headers" => {
            "Api-Version" => api_version_header,
          },
          "content" => document_content("GroupsToManyLinkageDocument"),
        )
      end

      it "returns 204 without content" do
        expect(responses.fetch("204")).to eq(no_content_response)
      end
    end
  end
end
