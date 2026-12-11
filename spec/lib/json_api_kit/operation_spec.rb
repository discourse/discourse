# frozen_string_literal: true

RSpec.describe JsonApiKit::Operation do
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title, :string, writable: true
      sort :title
      has_one :user, resource: UserResource, writable: true
      has_one :reviewer, resource: UserResource
      has_many :groups, resource: GroupResource, writable: true
    end
  end
  let(:to_one) { resource_class.relationship("user") }
  let(:read_only_to_one) { resource_class.relationship("reviewer") }
  let(:to_many) { resource_class.relationship("groups") }
  let(:all_methods) { %w[GET POST PATCH DELETE] }

  describe "resource operations" do
    let(:operations) do
      [
        JsonApiKit::Operation::Collection,
        JsonApiKit::Operation::Individual,
        JsonApiKit::Operation::Create,
        JsonApiKit::Operation::Update,
        JsonApiKit::Operation::Delete,
        JsonApiKit::Operation::Transition,
      ].map { it.new(resource: resource_class) }
    end

    it "declares subject, document, query_input, body, success_statuses, and compatible HTTP methods",
       :aggregate_failures do
      expect(operations.map(&:subject)).to all(eq(resource_class))
      expect(operations.to_h { [it.class, it.document] }).to eq(
        JsonApiKit::Operation::Collection => JsonApiKit::Document::Collection,
        JsonApiKit::Operation::Individual => JsonApiKit::Document::Individual,
        JsonApiKit::Operation::Create => JsonApiKit::Document::Individual,
        JsonApiKit::Operation::Update => JsonApiKit::Document::Individual,
        JsonApiKit::Operation::Delete => nil,
        JsonApiKit::Operation::Transition => JsonApiKit::Document::Individual,
      )
      expect(operations.to_h { [it.class, it.query_input] }).to eq(
        JsonApiKit::Operation::Collection => JsonApiKit::Request::Input::Collection,
        JsonApiKit::Operation::Individual => JsonApiKit::Request::Input::Individual,
        JsonApiKit::Operation::Create => JsonApiKit::Request::Input::Individual,
        JsonApiKit::Operation::Update => JsonApiKit::Request::Input::Individual,
        JsonApiKit::Operation::Delete => JsonApiKit::Request::Input::Empty,
        JsonApiKit::Operation::Transition => JsonApiKit::Request::Input::Individual,
      )
      expect(operations.to_h { [it.class, it.body] }).to eq(
        JsonApiKit::Operation::Collection => JsonApiKit::Request::Body::Empty,
        JsonApiKit::Operation::Individual => JsonApiKit::Request::Body::Empty,
        JsonApiKit::Operation::Create => JsonApiKit::Request::Body,
        JsonApiKit::Operation::Update => JsonApiKit::Request::Body::Update,
        JsonApiKit::Operation::Delete => JsonApiKit::Request::Body::Empty,
        JsonApiKit::Operation::Transition => JsonApiKit::Request::Body::Empty,
      )
      expect(operations.to_h { [it.class, it.success_statuses] }).to eq(
        JsonApiKit::Operation::Collection => %w[200],
        JsonApiKit::Operation::Individual => %w[200],
        JsonApiKit::Operation::Create => %w[201],
        JsonApiKit::Operation::Update => %w[200],
        JsonApiKit::Operation::Delete => %w[204],
        JsonApiKit::Operation::Transition => %w[200],
      )
      expect(
        operations.to_h { |op| [op.class, all_methods.select { op.compatible_with?(it) }] },
      ).to eq(
        JsonApiKit::Operation::Collection => %w[GET],
        JsonApiKit::Operation::Individual => %w[GET],
        JsonApiKit::Operation::Create => %w[POST],
        JsonApiKit::Operation::Update => %w[PATCH],
        JsonApiKit::Operation::Delete => %w[DELETE],
        JsonApiKit::Operation::Transition => %w[POST],
      )
    end

    describe "#inputs" do
      subject(:inputs) { operation.inputs(request, resource: resource_instance) }

      let(:resource_instance) { resource_class.new(guardian: Guardian.new) }
      let(:query_parameters) { {} }
      let(:raw_post) { "{" }
      let(:path_parameters) { {} }
      let(:request) do
        instance_double(ActionDispatch::Request, query_parameters:, raw_post:, path_parameters:)
      end

      context "with Operation::Create on a nested route" do
        let(:operation) { JsonApiKit::Operation::Create.new(resource: resource_class) }
        let(:document) do
          { "data" => { "type" => "topics", "attributes" => { "title" => "New" } } }
        end
        let(:raw_post) { document.to_json }
        let(:path_parameters) { { id: "42" } }

        it "ignores the parent route identifier" do
          expect(inputs.body.to_h).to eq(document)
        end
      end

      context "with Operation::Update" do
        let(:operation) { JsonApiKit::Operation::Update.new(resource: resource_class) }
        let(:document) do
          { "data" => { "type" => "topics", "id" => "42", "attributes" => { "title" => "New" } } }
        end
        let(:raw_post) { document.to_json }
        let(:path_parameters) { { id: "42" } }

        it "passes query_input and body to Request::Inputs" do
          expect(inputs.body.to_h).to eq(document)
        end
      end

      context "with Operation::Delete" do
        let(:operation) { JsonApiKit::Operation::Delete.new(resource: resource_class) }
        let(:query_parameters) { { "fields" => { "topics" => "title" } } }

        it "rejects query parameters through Request::Input::Empty" do
          expect { inputs }.to raise_error(
            JsonApiKit::Request::Invalid,
            "There is no parameter named fields.",
          )
        end
      end

      context "with Operation::Collection" do
        let(:operation) { JsonApiKit::Operation::Collection.new(resource: resource_class) }
        let(:query_parameters) { { "sort" => "title" } }

        it "parses collection query parameters through Request::Input::Collection" do
          expect(inputs.query.to_h[:sort]).to eq("title" => :asc)
        end
      end

      context "with Operation::Individual" do
        let(:operation) { JsonApiKit::Operation::Individual.new(resource: resource_class) }
        let(:query_parameters) { { "fields" => { "topics" => "title" } } }

        it "parses individual query parameters without reading the body" do
          expect(inputs.query.to_h[:fields]).to eq("topics" => ["title"])
        end
      end
    end
  end

  describe "relationship operations" do
    let(:operations) do
      [
        JsonApiKit::Operation::RelatedResources.new(
          resource: resource_class,
          relationship: to_many,
        ),
        JsonApiKit::Operation::RelatedResources.new(resource: resource_class, relationship: to_one),
        JsonApiKit::Operation::Linkage.new(resource: resource_class, relationship: to_many),
        JsonApiKit::Operation::Linkage.new(resource: resource_class, relationship: to_one),
        JsonApiKit::Operation::LinkageWrite.new(resource: resource_class, relationship: to_many),
        JsonApiKit::Operation::LinkageWrite.new(resource: resource_class, relationship: to_one),
        JsonApiKit::Operation::LinkageWrite.new(
          resource: resource_class,
          relationship: read_only_to_one,
        ),
      ]
    end

    it "derives subject, document, query_input, body, success_statuses, and compatible methods from the relationship",
       :aggregate_failures do
      expect(operations.map(&:subject)).to eq(
        [
          GroupResource,
          UserResource,
          GroupResource,
          UserResource,
          GroupResource,
          UserResource,
          UserResource,
        ],
      )
      expect(operations.map(&:document)).to eq(
        [
          JsonApiKit::Document::Collection,
          JsonApiKit::Document::RelatedResource,
          JsonApiKit::Document::Relationship,
          JsonApiKit::Document::Relationship::ToOne,
          JsonApiKit::Document::Relationship,
          JsonApiKit::Document::Relationship::ToOne,
          JsonApiKit::Document::Relationship::ToOne,
        ],
      )
      expect(operations.map(&:query_input)).to eq(
        [
          JsonApiKit::Request::Input::Collection,
          JsonApiKit::Request::Input::RelatedResource,
          JsonApiKit::Request::Input::Relationship,
          JsonApiKit::Request::Input::ToOneRelationship,
          JsonApiKit::Request::Input::Empty,
          JsonApiKit::Request::Input::Empty,
          JsonApiKit::Request::Input::Empty,
        ],
      )
      expect(operations.map(&:body)).to eq(
        [
          JsonApiKit::Request::Body::Empty,
          JsonApiKit::Request::Body::Empty,
          JsonApiKit::Request::Body::Empty,
          JsonApiKit::Request::Body::Empty,
          JsonApiKit::Request::Body::Linkage,
          JsonApiKit::Request::Body::Linkage,
          JsonApiKit::Request::Body::Linkage,
        ],
      )
      expect(operations.map(&:success_statuses)).to eq(
        [%w[200], %w[200], %w[200], %w[200], %w[200 204], %w[200 204], %w[200 204]],
      )
      expect(operations.map { |op| all_methods.select { op.compatible_with?(it) } }).to eq(
        [%w[GET], %w[GET], %w[GET], %w[GET], %w[POST PATCH DELETE], %w[PATCH], []],
      )
    end

    it "normalizes raw HTTP method names in #compatible_with?" do
      expect(
        JsonApiKit::Operation::LinkageWrite.new(resource: resource_class, relationship: to_one),
      ).to be_compatible_with("patch")
    end

    context "with value equality" do
      subject(:operation) do
        JsonApiKit::Operation::Linkage.new(resource: resource_class, relationship: to_one)
      end

      let(:same) do
        JsonApiKit::Operation::Linkage.new(resource: resource_class, relationship: to_one)
      end
      let(:other) do
        JsonApiKit::Operation::Linkage.new(resource: resource_class, relationship: to_many)
      end

      it "uses class, resource, and relationship for eql? and hash", :aggregate_failures do
        expect(operation).to eq(same).and eql(same)
        expect(operation.hash).to eq(same.hash)
        expect(operation).not_to eql(other)
      end
    end
  end
end
