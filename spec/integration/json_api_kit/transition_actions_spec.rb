# frozen_string_literal: true

module JsonApiKitTransitionSpec
  class GroupResource < JsonApiKit::Resource
    model Group
    type :groups

    attribute :name, :string, writable: true
    attribute :public_admission, :boolean
  end

  class PublishGroup
    include Service::Base

    model :group
    step :publish_group

    private

    def fetch_group(params:)
      Group.find_by(id: params.id)
    end

    def publish_group(group:)
      group.update!(public_admission: true)
    end
  end

  class GroupsController < JsonApiKit::BaseController
    resource GroupResource
    transition_action :publish

    def create
      service_params
      head :created
    end

    def publish
      PublishGroup.call(service_params) do |result|
        on_success { |group:| render_document(group) }
        on_model_not_found(:group) { raise Discourse::NotFound }
        on_failure { render_service_failure(result) }
      end
    end
  end
end

RSpec.describe JsonApiKitTransitionSpec::GroupsController, type: :request do
  fab!(:group) { Fabricate(:group, public_admission: false) }

  let(:version) { JsonApiKit::Timeline.current }
  let(:headers) { { "HTTP_API_VERSION" => version.to_s } }
  let(:parsed_body) { JSON.parse(response.body) }

  before do
    freeze_time(version.date)
    Rails.application.routes.disable_clear_and_finalize = true
    Rails.application.routes.draw do
      post "/api/groups" => "json_api_kit_transition_spec/groups#create"
      post "/api/groups/:id/publish" => "json_api_kit_transition_spec/groups#publish"
    end
    Rails.application.routes.disable_clear_and_finalize = false
  end

  after { Rails.application.reload_routes! }

  describe "#publish" do
    subject(:publish_group) { post(path, params: body, headers:) }

    let(:path) { "/api/groups/#{group.id}/publish" }
    let(:body) { nil }

    it "transitions the resource" do
      expect { publish_group }.to change { group.reload.public_admission }.to(true)
    end

    it "renders the resource document", :aggregate_failures do
      publish_group

      expect(response).to have_http_status(:ok)
      expect(parsed_body["data"]).to include(
        "type" => "groups",
        "id" => group.id.to_s,
        "attributes" => {
          "name" => group.name,
          "publicAdmission" => true,
        },
      )
    end

    context "when the request sends an unreadable body" do
      let(:headers) { super().merge("CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API) }
      let(:body) { "{" }

      it "transitions the resource" do
        expect { publish_group }.to change { group.reload.public_admission }.to(true)
      end
    end

    context "when a sparse fieldset is requested" do
      let(:path) { "#{super()}?fields[groups]=publicAdmission" }

      it "applies sparse fieldsets to the rendered document", :aggregate_failures do
        publish_group

        expect(response).to have_http_status(:ok)
        expect(parsed_body.dig("data", "attributes")).to eq("publicAdmission" => true)
      end
    end

    context "when an unsupported query parameter is supplied" do
      let(:path) { "#{super()}?unsupported=1" }

      it "rejects the query parameter", :aggregate_failures do
        publish_group

        expect(response).to have_http_status(:bad_request)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("detail" => "There is no parameter named unsupported."),
        )
      end

      it "does not run the transition" do
        expect { publish_group }.not_to change { group.reload.public_admission }
      end
    end
  end

  describe "#create" do
    subject(:create_group) { post("/api/groups", headers:) }

    it "requires a JSON:API request body", :aggregate_failures do
      create_group

      expect(response).to have_http_status(:bad_request)
      expect(parsed_body["errors"]).to contain_exactly(
        a_hash_including("title" => "Invalid request body"),
      )
    end
  end
end
