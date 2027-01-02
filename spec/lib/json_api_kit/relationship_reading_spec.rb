# frozen_string_literal: true

RSpec.describe JsonApiKit::RelationshipReading do
  let(:resource_class) do
    Class.new(JsonApiKit::Resource) do
      model Topic
      type :topics
      has_one :first_poster, resource: UserResource, writable: true
      has_many :featured_groups, resource: GroupResource, writable: true
    end
  end
  let(:controller) { Class.new(JsonApiKit::RelationshipsController) }

  describe ".relationship" do
    subject(:declare_relationship) { controller.relationship(name) }

    context "when the controller declares its resource" do
      before { controller.resource(resource_class) }

      context "when the name uses hyphens" do
        let(:name) { :"first-poster" }

        it "stores the resource's relationship name" do
          expect { declare_relationship }.to change(controller, :declared_relationship).to(
            "first_poster",
          )
        end
      end

      context "when the resource has no such relationship" do
        let(:name) { :unknown }

        it "rejects the name at declaration time" do
          expect { declare_relationship }.to raise_error(
            JsonApiKit::Resource::UnknownRelationship,
            /unknown/,
          )
        end
      end
    end

    context "when the controller has no resource" do
      let(:name) { :users }

      it "requires a resource declaration" do
        expect { declare_relationship }.to raise_error(
          JsonApiKit::EndpointController::Serving::MissingDeclaration,
        )
      end
    end
  end

  describe ".endpoints_for" do
    subject(:endpoints) { controller.endpoints_for(path:, http_method:, action_name:, defaults:) }

    let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/:relationship") }
    let(:http_method) { "POST" }
    let(:action_name) { "create" }
    let(:defaults) { {} }
    let(:controller) do
      owner_resource = resource_class
      Class.new(JsonApiKit::RelationshipsController) do
        resource owner_resource

        def create = head(:no_content)
      end
    end

    it "expands dynamic write routes only to relationships that allow the HTTP method" do
      expect(endpoints.map { [it.path.to_s, it.operation.class] }).to eq(
        [["/api/topics/:id/relationships/featured-groups", JsonApiKit::Operation::LinkageWrite]],
      )
    end

    context "when no relationship allows the write method" do
      let(:resource_class) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :topics
          has_one :first_poster, resource: UserResource
        end
      end

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /POST/,
        )
      end
    end

    context "when a static route declares neither a relationship nor a :relationship default" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/author") }
      let(:http_method) { "GET" }
      let(:action_name) { "show" }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /declare the relationship/,
        )
      end
    end

    context "when a static route names an unknown relationship" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/missing") }
      let(:http_method) { "GET" }
      let(:action_name) { "show" }
      let(:defaults) { { relationship: "missing" } }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /missing/,
        )
      end
    end

    context "when a static linkage write method is disallowed by the relationship" do
      let(:path) { JsonApiKit::Endpoint::Path.new("/api/topics/:id/relationships/first-poster") }
      let(:defaults) { { relationship: "first-poster" } }

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /POST/,
        )
      end
    end

    context "with a fixed-relationship controller and a dynamic :relationship segment" do
      let(:http_method) { "GET" }
      let(:action_name) { "show" }
      let(:controller) do
        owner_resource = resource_class
        Class.new(JsonApiKit::RelatedResourcesController) do
          resource owner_resource
          relationship :first_poster
        end
      end

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /fixed relationship/i,
        )
      end
    end

    context "with a constrained dynamic :relationship segment" do
      let(:http_method) { "GET" }
      let(:action_name) { "show" }
      let(:path) do
        JsonApiKit::Endpoint::Path.new(
          "/api/topics/:id/:relationship",
          constraints: [:relationship],
        )
      end

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /constrained dynamic :relationship/i,
        )
      end
    end

    context "with POST on a RelatedResourcesController even with no declared relationships" do
      let(:resource_class) do
        Class.new(JsonApiKit::Resource) do
          model Topic
          type :topics
        end
      end
      let(:action_name) { "show" }
      let(:controller) do
        owner_resource = resource_class
        Class.new(JsonApiKit::RelatedResourcesController) { resource owner_resource }
      end

      it "raises UnsupportedRoute" do
        expect { endpoints }.to raise_error(
          JsonApiKit::EndpointController::UnsupportedRoute,
          /POST/,
        )
      end
    end
  end
end
