# frozen_string_literal: true

RSpec.describe JsonApiKit::Endpoint::Path do
  describe ".from_pattern" do
    subject(:endpoint_path) { described_class.from_pattern(route_set.routes.first.path) }

    let(:route_set) { ActionDispatch::Routing::RouteSet.new }

    context "with a parameterized and constrained route" do
      before do
        route_set.draw do
          get "/api/topics/:id/:relationship" => "topics#index",
              :constraints => {
                relationship: /tags/,
              }
        end
      end

      it "strips the format suffix, extracts frozen parameters, and records constraints",
         :aggregate_failures do
        expect(endpoint_path).to have_attributes(
          to_s: "/api/topics/:id/:relationship",
          parameters: eq(%i[id relationship]).and(be_frozen),
        )
        expect(endpoint_path).to be_constrained(:relationship)
        expect(endpoint_path).not_to be_constrained(:id)
      end
    end

    context "with a glob segment" do
      before { route_set.draw { get "/api/topics/*rest" => "topics#index" } }

      it "raises Unsupported" do
        expect { endpoint_path }.to raise_error(described_class::Unsupported, /glob/i)
      end
    end

    context "with an optional segment other than format" do
      before { route_set.draw { get "/api/topics(/:extra)" => "topics#index" } }

      it "raises Unsupported" do
        expect { endpoint_path }.to raise_error(described_class::Unsupported, /optional/i)
      end
    end
  end

  describe "#dynamic?" do
    subject(:endpoint_path) { described_class.new("/api/topics/:id/:relationship") }

    it "checks whether the parameter is present", :aggregate_failures do
      expect(endpoint_path).to be_dynamic(:relationship)
      expect(endpoint_path).not_to be_dynamic(:missing)
    end
  end

  describe "#resolve" do
    subject(:resolved_path) { endpoint_path.resolve(:relationship, "first-poster") }

    let(:endpoint_path) do
      described_class.new("/api/:relationship_owner_id/:relationship", constraints: [:relationship])
    end

    it "replaces only the named segment, updates parameters, and drops its constraint",
       :aggregate_failures do
      expect(resolved_path).to have_attributes(
        to_s: "/api/:relationship_owner_id/first-poster",
        parameters: [:relationship_owner_id],
      )
      expect(resolved_path).not_to be_constrained(:relationship)
    end
  end

  describe "#template" do
    subject(:endpoint_path) { described_class.new("/api/topics/:id/relationships/:relationship") }

    it "yields each parameter symbol and substitutes the returned text", :aggregate_failures do
      expect(endpoint_path.template { "{#{it}}" }).to eq(
        "/api/topics/{id}/relationships/{relationship}",
      )
      expect(endpoint_path.template { "{}" }).to eq("/api/topics/{}/relationships/{}")
    end
  end
end
