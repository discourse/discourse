# frozen_string_literal: true

RSpec.describe JsonApiKit::BaseController::Action do
  subject(:action) { described_class.new(controller, name:, http_method:) }

  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      attribute :title
      sort :title
    end
  end
  let(:parent) do
    owner_resource = resource_class
    Class.new(JsonApiKit::BaseController) { resource owner_resource }
  end
  let(:controller) { Class.new(parent) }
  let(:name) { "index" }
  let(:http_method) { "GET" }

  describe "#operation" do
    subject(:operation) { action.operation }

    let(:cases) do
      [
        %w[index GET],
        %w[index PATCH],
        %w[show GET],
        %w[show HEAD],
        %w[show DELETE],
        %w[create POST],
        %w[update PATCH],
        %w[destroy DELETE],
      ]
    end

    it "classifies actions and HTTP methods as resource operations" do
      expect(
        cases.map do |action_name, method|
          described_class.new(controller, name: action_name, http_method: method).operation
        end,
      ).to eq(
        [
          JsonApiKit::Operation::Collection,
          JsonApiKit::Operation::Collection,
          JsonApiKit::Operation::Individual,
          JsonApiKit::Operation::Individual,
          JsonApiKit::Operation::Individual,
          JsonApiKit::Operation::Create,
          JsonApiKit::Operation::Update,
          JsonApiKit::Operation::Delete,
        ].map { it.new(resource: resource_class) },
      )
    end

    context "when the action is declared as a transition" do
      let(:name) { "restore" }
      let(:http_method) { "POST" }

      before { controller.transition_action :restore }

      it { is_expected.to eq(JsonApiKit::Operation::Transition.new(resource: resource_class)) }
    end

    context "when the controller overrides index" do
      let(:controller) { Class.new(parent) { def index = render_document([]) } }

      it "raises UnsupportedRoute for GET" do
        expect { operation }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /custom index/,
        )
      end

      context "with a write HTTP method" do
        let(:http_method) { "PATCH" }

        it { is_expected.to eq(JsonApiKit::Operation::Update.new(resource: resource_class)) }
      end
    end
  end

  describe "#inputs" do
    subject(:inputs) { action.inputs(request, resource: resource_instance) }

    let(:resource_instance) { resource_class.new(guardian: Guardian.new) }
    let(:query_parameters) { { "sort" => "title" } }
    let(:request) do
      instance_double(ActionDispatch::Request, query_parameters:, raw_post: "", path_parameters: {})
    end

    it "uses Operation::Collection inputs for the built-in index action" do
      expect(inputs.query.to_h[:sort]).to eq("title" => :asc)
    end

    context "when the controller overrides index" do
      let(:controller) { Class.new(parent) { def index = render_document([]) } }

      it "rejects collection-only query parameters" do
        expect { inputs }.to raise_error(
          JsonApiKit::Request::Invalid,
          "There is no parameter named sort.",
        )
      end

      context "with individual query parameters" do
        let(:query_parameters) { { "fields" => { "topics" => "title" } } }

        it "parses them through Request::Input::Individual" do
          expect(inputs.query.to_h[:fields]).to eq("topics" => ["title"])
        end
      end
    end
  end
end
