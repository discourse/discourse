# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::ErrorDocumentSchema do
  subject(:ref) { described_class.new(components:).ref }

  let(:components) { JsonApiKit::OpenApi::Components.new(edition: JsonApiKit::Edition.current) }

  describe "#ref" do
    it "registers ErrorDocument and Error schemas", :aggregate_failures do
      expect(ref).to eq("$ref" => "#/components/schemas/ErrorDocument")
      expect(components.to_h.dig("schemas", "ErrorDocument")).to eq(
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
      expect(components.to_h.dig("schemas", "Error")).to include(
        "additionalProperties" => false,
        "required" => %w[status title],
      )
    end
  end
end
