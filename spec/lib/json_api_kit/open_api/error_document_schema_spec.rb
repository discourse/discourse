# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::ErrorDocumentSchema do
  describe "#ref" do
    subject(:ref) { described_class.new(components:).ref }

    let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }
    let(:schemas) { components.to_h.fetch("schemas") }

    before { ref }

    it "returns a reference to ErrorDocument" do
      is_expected.to eq("$ref" => "#/components/schemas/ErrorDocument")
    end

    it "registers ErrorDocument with a required nonempty array of Error items" do
      expect(schemas.fetch("ErrorDocument")).to eq(
        "type" => "object",
        "additionalProperties" => false,
        "required" => ["errors"],
        "properties" => {
          "errors" => {
            "type" => "array",
            "minItems" => 1,
            "items" => {
              "$ref" => "#/components/schemas/Error",
            },
          },
        },
      )
    end

    it "registers Error with strict properties and open meta" do
      expect(schemas.fetch("Error")).to match(
        "type" => "object",
        "additionalProperties" => false,
        "required" => contain_exactly("status", "title"),
        "properties" => {
          "status" => {
            "type" => "string",
          },
          "title" => {
            "type" => "string",
          },
          "detail" => {
            "type" => "string",
          },
          "source" => {
            "type" => "object",
            "additionalProperties" => false,
            "properties" => {
              "pointer" => {
                "type" => "string",
              },
              "parameter" => {
                "type" => "string",
              },
              "header" => {
                "type" => "string",
              },
            },
          },
          "links" => {
            "type" => "object",
            "additionalProperties" => false,
            "required" => ["type"],
            "properties" => {
              "type" => {
                "type" => "string",
              },
            },
          },
          "meta" => {
            "type" => "object",
          },
        },
      )
    end
  end
end
