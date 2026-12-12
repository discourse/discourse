# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryGroupRelationshipsController, type: :request do
  fab!(:admin)
  fab!(:first_group, :group)
  fab!(:second_group, :group)
  fab!(:third_group, :group)
  fab!(:query) { Fabricate(:query, groups: [first_group, second_group]) }

  let(:user) { admin }
  let(:path) { "/api/data-explorer/queries/#{query.id}/relationships/groups" }
  let(:headers) do
    {
      "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s,
      "CONTENT_TYPE" => JsonApiKit::MediaType::JSON_API,
    }
  end
  let(:group_ids) { [second_group.id, third_group.id] }
  let(:payload) { { data: group_ids.map { { type: "groups", id: it.to_s } } }.to_json }
  let(:parsed_body) { JSON.parse(response.body) }

  before do
    SiteSetting.data_explorer_enabled = true
    host! Discourse.current_hostname
    sign_in(user)
  end

  describe "#create" do
    subject(:add_groups) { post(path, params: payload, headers:) }

    it "adds the missing requested groups", :aggregate_failures do
      add_groups

      expect(response).to have_http_status(:no_content)
      expect(query.reload.group_ids).to contain_exactly(
        first_group.id,
        second_group.id,
        third_group.id,
      )
    end

    context "when group IDs are empty" do
      let(:group_ids) { [] }

      it "returns a validation error for data", :aggregate_failures do
        add_groups

        expect(response).to have_http_status(:unprocessable_entity)
        expect(parsed_body["errors"]).to contain_exactly(
          a_hash_including("source" => { "pointer" => "/data" }),
        )
      end
    end

    context "when a requested group does not exist" do
      let(:group_ids) { [third_group.id, Group.maximum(:id).next] }

      it "returns not found" do
        add_groups

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when the query is hidden" do
      before { query.update!(hidden: true) }

      it "returns not found" do
        add_groups

        expect(response).to have_http_status(:not_found)
      end

      context "when group IDs are empty" do
        let(:group_ids) { [] }

        it "returns not found" do
          add_groups

          expect(response).to have_http_status(:not_found)
        end
      end
    end

    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it "returns forbidden" do
        add_groups

        expect(response).to have_http_status(:forbidden)
      end
    end
  end

  describe "#update" do
    subject(:replace_groups) { patch(path, params: payload, headers:) }

    it "replaces the query's groups", :aggregate_failures do
      replace_groups

      expect(response).to have_http_status(:no_content)
      expect(query.reload.group_ids).to contain_exactly(second_group.id, third_group.id)
    end

    context "when a requested group does not exist" do
      let(:group_ids) { [third_group.id, Group.maximum(:id).next] }

      it "returns not found" do
        replace_groups

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  describe "#destroy" do
    subject(:remove_groups) { delete(path, params: payload, headers:) }

    it "removes only the requested groups", :aggregate_failures do
      remove_groups

      expect(response).to have_http_status(:no_content)
      expect(query.reload.group_ids).to contain_exactly(first_group.id)
    end

    context "when the query is hidden and group IDs are empty" do
      let(:group_ids) { [] }

      before { query.update!(hidden: true) }

      it "returns not found" do
        remove_groups

        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
