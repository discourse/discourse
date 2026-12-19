# frozen_string_literal: true

RSpec.describe JsonApiKit::Endpoints do
  describe ".from_routes" do
    subject(:endpoints) { described_class.from_routes(route_set.routes) }

    let(:route_set) { ActionDispatch::Routing::RouteSet.new }
    let(:topic_resource) do
      Class.new(JsonApiKit::Resource) do
        model Topic
        type :topics
        has_one :first_poster, resource: UserResource, writable: true
        has_many :featured_groups, resource: GroupResource, writable: true
      end
    end
    let(:topics_controller) do
      owner_resource = topic_resource
      Class.new(JsonApiKit::BaseController) do
        resource owner_resource

        def destroy = head(:no_content)
      end
    end
    let(:related_controller) do
      owner_resource = topic_resource
      Class.new(JsonApiKit::RelatedResourcesController) { resource owner_resource }
    end
    let(:relationships_controller) do
      owner_resource = topic_resource
      Class.new(JsonApiKit::RelationshipsController) { resource owner_resource }
    end
    let(:plain_controller) { Class.new(ApplicationController) { def index = head(:ok) } }
    let(:controller_namespace) { Module.new }
    let(:controllers) do
      {
        TopicsController: topics_controller,
        RelatedController: related_controller,
        RelationshipsController: relationships_controller,
        PlainController: plain_controller,
      }
    end

    around do |example|
      stub_const(Object, :JsonApiKitEndpointsSpec, controller_namespace) do
        controllers.each { |name, klass| controller_namespace.const_set(name, klass) }
        example.run
      end
    end

    context "with Kit and non-Kit routes" do
      before do
        route_set.draw do
          get "/plain" => "json_api_kit_endpoints_spec/plain#index"
          get "/legacy" => redirect("/plain")
          get "/api/topics" => "json_api_kit_endpoints_spec/topics#index"
          get "/api/topics/:id/first-poster" => "json_api_kit_endpoints_spec/related#show",
              :defaults => {
                relationship: "first-poster",
              }
          get "/api/topics/:id/relationships/:relationship" =>
                "json_api_kit_endpoints_spec/relationships#show"
        end
      end

      it "returns a frozen array of only Kit endpoints with resolved operations",
         :aggregate_failures do
        expect(endpoints).to be_frozen
        expect(
          endpoints.map { [it.path.to_s, it.controller, it.operation.class] },
        ).to contain_exactly(
          ["/api/topics", topics_controller, JsonApiKit::Operation::Collection],
          [
            "/api/topics/:id/first-poster",
            related_controller,
            JsonApiKit::Operation::RelatedResources,
          ],
          [
            "/api/topics/:id/relationships/first-poster",
            relationships_controller,
            JsonApiKit::Operation::Linkage,
          ],
          [
            "/api/topics/:id/relationships/featured-groups",
            relationships_controller,
            JsonApiKit::Operation::Linkage,
          ],
        )
      end
    end

    context "when a route accepts multiple HTTP methods" do
      before do
        route_set.draw do
          match "/api/topics/:id" => "json_api_kit_endpoints_spec/topics#destroy",
                :via => %i[patch delete]
        end
      end

      it "emits one endpoint per HTTP method" do
        expect(endpoints.map { [it.http_method, it.operation.class] }).to eq(
          [
            [JsonApiKit::HttpMethod::PATCH, JsonApiKit::Operation::Update],
            [JsonApiKit::HttpMethod::DELETE, JsonApiKit::Operation::Delete],
          ],
        )
      end
    end

    context "when a BaseController route has a :relationship parameter" do
      before do
        route_set.draw do
          get "/api/topics/:relationship" => "json_api_kit_endpoints_spec/topics#show"
        end
      end

      it "does not expand the route as relationship endpoints" do
        expect(endpoints.map { [it.path.to_s, it.path.parameters, it.operation.class] }).to eq(
          [["/api/topics/:relationship", [:relationship], JsonApiKit::Operation::Individual]],
        )
      end
    end

    context "with undocumentable routes" do
      context "with an unsupported HTTP method" do
        before do
          route_set.draw do
            match "/api/topics" => "json_api_kit_endpoints_spec/topics#index", :via => :all
          end
        end

        it "wraps HttpMethod::Unsupported as UndocumentableRoute" do
          expect { endpoints }.to raise_error(
            JsonApiKit::Endpoints::UndocumentableRoute,
            /HTTP method/i,
          )
        end
      end

      context "with an unsupported path pattern" do
        before do
          route_set.draw { get "/api/topics/*rest" => "json_api_kit_endpoints_spec/topics#index" }
        end

        it "wraps Endpoint::Path::Unsupported as UndocumentableRoute" do
          expect { endpoints }.to raise_error(JsonApiKit::Endpoints::UndocumentableRoute, /glob/i)
        end
      end

      context "with an unsupported EndpointController route" do
        before do
          route_set.draw do
            get "/api/topics/missing" => "json_api_kit_endpoints_spec/topics#missing"
          end
        end

        it "wraps EndpointController::UnsupportedRoute as UndocumentableRoute naming the route" do
          expect { endpoints }.to raise_error(
            JsonApiKit::Endpoints::UndocumentableRoute,
            %r{/api/topics/missing.*missing},
          )
        end
      end

      context "with a write method routed to an inherited fetch action" do
        before do
          route_set.draw do
            match "/api/topics/:id" => "json_api_kit_endpoints_spec/topics#show",
                  :via => %i[get delete]
          end
        end

        it "wraps EndpointController::UnsupportedRoute as UndocumentableRoute" do
          expect { endpoints }.to raise_error(
            JsonApiKit::Endpoints::UndocumentableRoute,
            %r{/api/topics/:id.*Individual.*DELETE},
          )
        end
      end

      context "with a custom index action" do
        let(:topics_controller) do
          owner_resource = topic_resource
          Class.new(JsonApiKit::BaseController) do
            resource owner_resource

            def index = render_document([])
          end
        end

        before do
          route_set.draw { get "/api/topics" => "json_api_kit_endpoints_spec/topics#index" }
        end

        it "wraps EndpointController::UnsupportedRoute as UndocumentableRoute" do
          expect { endpoints }.to raise_error(
            JsonApiKit::Endpoints::UndocumentableRoute,
            %r{/api/topics.*custom index},
          )
        end
      end
    end
  end
end
