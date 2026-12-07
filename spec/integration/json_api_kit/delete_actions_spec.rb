# frozen_string_literal: true

module JsonApiKitDeleteSpec
  class GroupResource < JsonApiKit::Resource
    model Group
    type :groups

    attribute :name
  end

  class DestroyGroup
    include Service::Base

    model :group
    step :destroy_group

    private

    def fetch_group(params:)
      Group.find_by(id: params.id)
    end

    def destroy_group(group:)
      if group.automatic
        group.errors.add(:base, "cannot delete an automatic group")
        raise ActiveRecord::RecordInvalid, group
      end
      group.destroy!
    end
  end

  class GroupsController < JsonApiKit::BaseController
    resource GroupResource

    def destroy
      DestroyGroup.call(service_params) do |result|
        on_success { head :no_content }
        on_model_not_found(:group) { raise Discourse::NotFound }
        on_failure { render_service_failure(result) }
      end
    end
  end
end

RSpec.describe JsonApiKitDeleteSpec::GroupsController, type: :request do
  fab!(:group)

  let(:version) { JsonApiKit::Timeline.current }
  let(:headers) { { "HTTP_API_VERSION" => version.to_s } }
  let(:path) { "/api/groups/#{group.id}" }
  let(:parsed_body) { JSON.parse(response.body) }

  before do
    freeze_time(version.date)
    Rails.application.routes.disable_clear_and_finalize = true
    Rails.application.routes.draw do
      delete "/api/groups/:id" => "json_api_kit_delete_spec/groups#destroy"
    end
    Rails.application.routes.disable_clear_and_finalize = false
  end

  after { Rails.application.reload_routes! }

  describe "#destroy" do
    subject(:delete_group) { delete(path, params: body, headers:) }

    let(:body) { nil }

    shared_examples "a deleted group" do
      it "deletes the resource", :aggregate_failures do
        expect { delete_group }.to change { Group.exists?(group.id) }.to(false)
        expect(response).to have_http_status(:no_content)
      end
    end

    it_behaves_like "a deleted group"

    context "when the request sends an unreadable body" do
      let(:content_type) { JsonApiKit::MediaType::JSON_API }
      let(:headers) { super().merge("CONTENT_TYPE" => content_type) }
      let(:body) { "{" }

      it_behaves_like "a deleted group"

      context "when the content type is application/json" do
        let(:content_type) { "application/json" }

        it_behaves_like "a deleted group"
      end
    end

    context "when a query parameter is supplied" do
      let(:path) { "#{super()}?fields[groups]=name" }

      it "rejects the query parameter", :aggregate_failures do
        expect { delete_group }.not_to change { Group.exists?(group.id) }
        expect(response).to have_http_status(:bad_request)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("detail" => "There is no parameter named fields."),
        )
      end
    end

    context "when validation fails during deletion" do
      fab!(:group) { Fabricate(:group, automatic: true) }

      let(:error) { parsed_body["errors"].sole }

      it "returns a validation error without a source", :aggregate_failures do
        delete_group

        expect(response).to have_http_status(:unprocessable_entity)
        expect(error).to include("detail" => "cannot delete an automatic group")
        expect(error).not_to have_key("source")
      end
    end
  end
end
