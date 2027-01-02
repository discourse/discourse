# frozen_string_literal: true

RSpec.describe JsonApiKit::DefaultSorts do
  subject(:defaults) { described_class.new(changes) }

  let(:changes) do
    [
      Class
        .new(JsonApiKit::VersionChange) do
          resource(:topics) { changed_default_sort from: { created_at: :desc } }
        end
        .new(__FILE__),
    ]
  end
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      sort :created_at
      default_sort created_at: :asc
    end
  end

  describe "#for" do
    subject(:ordering) { defaults.for(resource_class) }

    it "returns the ordering from the resource's history" do
      expect(ordering).to eq("created_at" => :desc)
    end

    it "reuses the resolved ordering for the resource class" do
      expect(defaults.for(resource_class)).to equal(ordering)
    end

    context "when another edition uses the current defaults" do
      let(:edition) { JsonApiKit::Edition.new(changes) }
      let(:current_edition) { JsonApiKit::Edition.current }

      before { edition.default_sorts.for(resource_class) }

      it "resolves that edition's default" do
        expect(current_edition.default_sorts.for(resource_class)).to eq("created_at" => :asc)
      end
    end

    context "when two resource classes share a type" do
      let(:changes) { [] }
      let(:other_resource_class) { Class.new(resource_class) { default_sort created_at: :desc } }

      before { ordering }

      it "resolves each resource class's own default" do
        expect(defaults.for(other_resource_class)).to eq("created_at" => :desc)
      end
    end
  end
end
