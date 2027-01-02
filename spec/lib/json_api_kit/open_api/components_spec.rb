# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Components do
  let(:components) { described_class.new(edition:) }
  let(:edition) { JsonApiKit::Edition.current }

  describe "#schema_for" do
    subject(:resource_ref) do
      components.schema_for(GroupResource, "Resource") { { "type" => "object" } }
    end

    it "names the schema from the resource wire type and role" do
      is_expected.to eq("$ref" => "#/components/schemas/GroupsResource")
    end
  end

  describe "#schema" do
    subject(:schema_ref) { components.schema(name, source:) { schema } }

    let(:name) { "GroupsResource" }
    let(:source) { [GroupResource, :resource] }
    let(:schema) { { "type" => "object" } }

    it "returns a reference to the schema" do
      is_expected.to eq("$ref" => "#/components/schemas/GroupsResource")
    end

    it "registers the schema under its name" do
      expect { schema_ref }.to change { components.to_h.dig("schemas", name) }.to(schema)
    end

    context "when a schema refers to itself" do
      let(:name) { "NodeResource" }
      let(:source) { :node }
      let(:schema) { { "properties" => { "parent" => components.schema(name, source:) { {} } } } }

      it "references the same schema for the parent property" do
        expect { schema_ref }.to change {
          components.to_h.dig("schemas", name, "properties", "parent")
        }.to("$ref" => "#/components/schemas/NodeResource")
      end
    end

    context "when the same source registers the same component again" do
      let(:schema) { raise "unexpected rebuild" }

      before { components.schema(name, source:) { { "type" => "object" } } }

      it "returns the reference without evaluating the block again" do
        is_expected.to eq("$ref" => "#/components/schemas/GroupsResource")
      end
    end

    context "when a different source registers the same component name" do
      let(:source) { [UserResource, :resource] }
      let(:schema) { { "type" => "string" } }

      before do
        components.schema(name, source: [GroupResource, :resource]) { { "type" => "object" } }
      end

      def attempt_registration
        schema_ref
      rescue described_class::Collision
        nil
      end

      it "names both sources in the collision error" do
        expect { schema_ref }.to raise_error(
          described_class::Collision,
          /GroupResource.*UserResource/,
        )
      end

      it "preserves the original schema" do
        expect { attempt_registration }.not_to change { components.to_h.dig("schemas", name) }.from(
          "type" => "object",
        )
      end
    end

    context "when the component name contains invalid characters" do
      let(:name) { "plugin/GroupsResource" }

      it "raises ArgumentError" do
        expect { schema_ref }.to raise_error(ArgumentError, /component name/i)
      end
    end

    context "when the schema block raises an error" do
      before do
        components.schema(name, source: :first) { raise KeyError }
      rescue KeyError
        nil
      end

      it "allows another source to register the same name" do
        expect { schema_ref }.to change { components.to_h.dig("schemas", name) }.to(schema)
      end
    end
  end

  describe "#to_h" do
    subject(:sections) { components.to_h }

    context "when some sections are empty" do
      let(:component_names) { sections.transform_values(&:keys) }

      before do
        components.schema("UsersResource", source: :users) { { "type" => "object" } }
        components.schema("GroupsResource", source: :groups) { { "type" => "object" } }
        components.header("Location", source: :location) { { "schema" => { "type" => "string" } } }
        components.header("ApiVersion", source: :api_version) do
          { "schema" => { "type" => "string", "format" => "date" } }
        end
      end

      it "sorts component names within each section" do
        expect(component_names).to include(
          "schemas" => %w[GroupsResource UsersResource],
          "headers" => %w[ApiVersion Location],
        )
      end

      it "omits empty sections" do
        expect(sections.keys).to contain_exactly("schemas", "headers")
      end
    end

    context "when two sections use the same component name" do
      let(:header) { { "schema" => { "type" => "string" } } }
      let(:parameter) { { "name" => "Api-Version", "in" => "header" } }

      before do
        components.header("ApiVersion", source: :api_version_header) { header }
        components.parameter("ApiVersion", source: :api_version_parameter) { parameter }
      end

      it "keeps the definitions independent" do
        is_expected.to include(
          "parameters" => {
            "ApiVersion" => parameter,
          },
          "headers" => {
            "ApiVersion" => header,
          },
        )
      end
    end

    context "when components register in reverse section order" do
      before do
        components.response("Error", source: :error_response) { { "description" => "Error" } }
        components.header("Location", source: :location) { { "schema" => { "type" => "string" } } }
        components.parameter("ApiVersion", source: :api_version) do
          { "name" => "Api-Version", "in" => "header" }
        end
        components.schema("GroupsResource", source: :groups) { { "type" => "object" } }
      end

      it "returns the sections in a fixed order" do
        expect(sections.keys).to eq(%w[schemas parameters headers responses])
      end
    end
  end
end
