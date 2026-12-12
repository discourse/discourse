# frozen_string_literal: true

RSpec.describe JsonApiKit::Request::Input do
  let(:resource) { resource_class.new(guardian:, edition:) }
  let(:guardian) { Guardian.new }
  let(:edition) { JsonApiKit::Edition.current }
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      sort :title
      default_sort title: :asc
    end
  end
  let(:default_sorts) { edition.default_sorts }

  describe ".contract_class" do
    let(:filtering_input_classes) do
      [
        JsonApiKit::Request::Input::Collection,
        JsonApiKit::Request::Input::Individual,
        JsonApiKit::Request::Input::RelatedResource,
        JsonApiKit::Request::Input::Relationship,
        JsonApiKit::Request::Input::ToOneRelationship,
      ]
    end
    let(:input_classes) { [*filtering_input_classes, JsonApiKit::Request::Input::Empty] }

    it "exposes the contract class and local filter capability for every input subclass",
       :aggregate_failures do
      expect(input_classes.to_h { [it, it.contract_class] }).to eq(
        JsonApiKit::Request::Input::Collection => JsonApiKit::Request::Contract::Collection,
        JsonApiKit::Request::Input::Individual => JsonApiKit::Request::Contract::Individual,
        JsonApiKit::Request::Input::RelatedResource =>
          JsonApiKit::Request::Contract::RelatedResource,
        JsonApiKit::Request::Input::Relationship => JsonApiKit::Request::Contract::Relationship,
        JsonApiKit::Request::Input::ToOneRelationship =>
          JsonApiKit::Request::Contract::ToOneRelationship,
        JsonApiKit::Request::Input::Empty => JsonApiKit::Request::Contract,
      )
      expect(filtering_input_classes.to_h { [it, it.contract_class.local_filters?] }).to eq(
        JsonApiKit::Request::Input::Collection => true,
        JsonApiKit::Request::Input::Individual => false,
        JsonApiKit::Request::Input::RelatedResource => true,
        JsonApiKit::Request::Input::Relationship => true,
        JsonApiKit::Request::Input::ToOneRelationship => true,
      )
    end
  end

  describe ".with_defaults" do
    subject(:parameters) { described_class.with_defaults(input, resource:, default_sorts:) }

    let(:input) { { page: { size: 1 } } }

    it "adds the default to the request parameters" do
      expect(parameters).to eq("page" => { size: 1 }, "sort" => { "title" => :asc })
    end

    it "preserves the original parameters" do
      parameters
      expect(input).to eq(page: { size: 1 })
    end

    context "when the request already has an ordering" do
      let(:input) { { "sort" => { "title" => :desc } } }

      it "preserves the explicit ordering" do
        expect(parameters).to eq(input)
      end
    end

    context "when the request has an empty ordering" do
      let(:input) { { "sort" => {} } }

      it "preserves the resolved empty ordering" do
        expect(parameters).to eq(input)
      end
    end

    context "when the request has an invalid ordering" do
      let(:input) { { "sort" => false } }

      it "preserves the value for validation" do
        expect(parameters).to eq(input)
      end
    end
  end
end
