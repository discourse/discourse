# frozen_string_literal: true

RSpec.describe JsonApiKit::OpenApi::Components do
  subject(:components) { described_class.new(edition:) }

  let(:edition) { JsonApiKit::Edition.current }

  describe "#schema_for" do
    subject(:ref) { components.schema_for(GroupResource, "Resource") { { "type" => "object" } } }

    it "names the schema from the resource wire type and role" do
      expect(ref).to eq("$ref" => "#/components/schemas/GroupsResource")
    end
  end

  describe "#schema" do
    it "registers a component and returns its $ref" do
      expect(
        components.schema("GroupsResource", source: [GroupResource, :resource]) do
          { "type" => "object" }
        end,
      ).to eq("$ref" => "#/components/schemas/GroupsResource")
    end

    it "reuses an existing component registered by the same source" do
      expect do
        2.times do
          components.schema("GroupsResource", source: [GroupResource, :resource]) do
            { "type" => "object" }
          end
        end
      end.to change { components.to_h.fetch("schemas", {}).size }.to(1)
    end

    it "handles cyclic references from the same source" do
      components.schema("NodeResource", source: %i[node resource]) do
        {
          "properties" => {
            "parent" => components.schema("NodeResource", source: %i[node resource]) { {} },
          },
        }
      end

      expect(components.to_h.dig("schemas", "NodeResource", "properties", "parent")).to eq(
        "$ref" => "#/components/schemas/NodeResource",
      )
    end

    context "when a different source registers the same component name" do
      before do
        components.schema("TopicsResource", source: [GroupResource, :resource]) do
          { "type" => "object" }
        end
      end

      it "raises Collision naming both sources and preserves the original schema",
         :aggregate_failures do
        2.times do
          expect do
            components.schema("TopicsResource", source: [UserResource, :resource]) do
              { "type" => "string" }
            end
          end.to raise_error(described_class::Collision, /GroupResource.*UserResource/)
        end
        expect(components.to_h.dig("schemas", "TopicsResource")).to eq("type" => "object")
      end
    end

    context "when the first registered source is falsey" do
      before { components.schema("TopicsResource", source: false) { { "type" => "object" } } }

      it "still raises Collision for a different source and preserves the original schema",
         :aggregate_failures do
        expect do
          components.schema("TopicsResource", source: true) { { "type" => "string" } }
        end.to raise_error(described_class::Collision, /false.*true/)
        expect(components.to_h.dig("schemas", "TopicsResource")).to eq("type" => "object")
      end
    end

    context "when the component name contains invalid characters" do
      it "raises ArgumentError" do
        expect do
          components.schema("plugin/TopicsResource", source: :test) { {} }
        end.to raise_error(ArgumentError, /component name/i)
      end
    end

    context "when the schema block raises an error" do
      it "does not retain the failed source registration" do
        expect do
          components.schema("BrokenResource", source: :first) { raise "boom" }
        end.to raise_error("boom")

        expect(
          components.schema("BrokenResource", source: :second) { { "type" => "object" } },
        ).to eq("$ref" => "#/components/schemas/BrokenResource")
      end
    end
  end

  describe "#to_h" do
    before do
      components.schema("UsersResource", source: :users) { { "type" => "object" } }
      components.schema("GroupsResource", source: :groups) { { "type" => "object" } }
      components.header("ApiVersion", source: :api_version) do
        { "schema" => { "type" => "string" } }
      end
    end

    it "sorts component names within each section and omits empty sections", :aggregate_failures do
      expect(components.to_h.keys).to eq(%w[schemas headers])
      expect(components.to_h.fetch("schemas").keys).to eq(%w[GroupsResource UsersResource])
    end
  end
end
