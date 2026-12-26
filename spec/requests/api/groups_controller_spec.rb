# frozen_string_literal: true

RSpec.describe "JSON:API groups", type: :request do
  fab!(:admin)
  fab!(:group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }

  let(:user) { admin }
  let(:id) { group.id }
  let(:headers) { { "HTTP_API_VERSION" => JsonApiKit::Timeline.current.to_s } }

  describe "#index" do
    it "returns only the matching group to an admin" do
      sign_in(admin)
      get("/api/groups", params: { filter: { name: group.name } }, headers:)

      expect(JSON.parse(response.body).fetch("data").sole).to include(
        "type" => "groups",
        "id" => group.id.to_s,
        "attributes" => {
          "name" => group.name,
        },
      )
    end

    it "returns an empty collection when no name matches" do
      sign_in(admin)
      get("/api/groups", params: { filter: { name: "missing_group" } }, headers:)

      expect(JSON.parse(response.body).fetch("data")).to eq([])
    end

    it "continues a name-sorted collection through the next link" do
      host! Discourse.current_hostname
      sign_in(admin)
      names = %w[alpha_group beta_group]
      names.reverse_each { |name| Fabricate(:group, name:) }

      get(
        "/api/groups",
        params: {
          filter: {
            name: names,
          },
          sort: "name",
          page: {
            size: 1,
          },
        },
        headers:,
      )
      expect(response).to have_http_status(:ok), response.body
      first_page = JSON.parse(response.body)
      expect(first_page.fetch("data").sole.dig("attributes", "name")).to eq(names.first)

      get(first_page.dig("links", "next"), headers:)
      second_page = JSON.parse(response.body)
      expect(second_page.fetch("data").sole.dig("attributes", "name")).to eq(names.second)
      expect(second_page.dig("links", "next")).to be_nil
    end

    it "rejects an undeclared sort" do
      sign_in(admin)
      get("/api/groups", params: { sort: "unknown" }, headers:)

      expect(response).to have_http_status(:bad_request)
    end

    it "denies access to a non-admin" do
      sign_in(Fabricate(:user))
      get("/api/groups", headers:)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "GET /show" do
    before do
      sign_in(user)
      get("/api/groups/#{id}", headers:)
    end

    it "returns the group to an admin" do
      expect(JSON.parse(response.body).fetch("data")).to include(
        "type" => "groups",
        "id" => group.id.to_s,
        "attributes" => {
          "name" => group.name,
        },
      )
    end

    context "when the user is not an admin" do
      fab!(:visitor, :user)

      let(:user) { visitor }

      it { expect(response).to have_http_status(:forbidden) }
    end

    context "when the group does not exist" do
      let(:id) { Group.maximum(:id) + 1 }

      it { expect(response).to have_http_status(:not_found) }
    end
  end
end
