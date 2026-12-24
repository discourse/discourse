# frozen_string_literal: true

RSpec.describe DiscourseDataExplorer::QueryVersionsController do
  fab!(:admin)
  fab!(:author, :admin)
  fab!(:query) { Fabricate(:query, name: "Signups", sql: "SELECT 1") }

  before do
    SiteSetting.data_explorer_enabled = true
    query.update!(sql: "SELECT 2")
    query.record_version!(user: author)
  end

  describe "#index" do
    def list_versions(query_id = query.id)
      get "/admin/plugins/discourse-data-explorer/queries/#{query_id}/versions.json"
    end

    it "lists the versions of the query, newest first" do
      sign_in(admin)

      list_versions

      expect(response.status).to eq(200)
      expect(response.parsed_body["query"]).to eq("id" => query.id, "name" => "Signups")
      expect(response.parsed_body["versions"]).to match(
        [
          a_hash_including(
            "version_number" => 2,
            "name" => "Signups",
            "sql" => "SELECT 2",
            "run_count" => 0,
            "user" => a_hash_including("username" => author.username),
          ),
          a_hash_including("version_number" => 1, "sql" => "SELECT 1", "user" => nil),
        ],
      )
    end

    it "returns 404 for a deleted query" do
      sign_in(admin)
      query.update!(hidden: true)

      list_versions

      expect(response.status).to eq(404)
    end

    it "is not available to moderators" do
      sign_in(Fabricate(:moderator))

      list_versions

      expect(response.status).to eq(403)
    end
  end

  describe "#restore" do
    def restore_version(version_number)
      post "/admin/plugins/discourse-data-explorer/queries/#{query.id}/versions/#{version_number}/restore.json"
    end

    it "restores the version and returns the query" do
      sign_in(admin)

      restore_version(1)

      expect(response.status).to eq(200)
      expect(response.parsed_body["query"]).to include("id" => query.id, "sql" => "SELECT 1")
      expect(query.reload.sql).to eq("SELECT 1")
    end

    it "returns 404 for a version the query does not have" do
      sign_in(admin)

      restore_version(9)

      expect(response.status).to eq(404)
      expect(query.reload.sql).to eq("SELECT 2")
    end

    it "is not available to moderators" do
      sign_in(Fabricate(:moderator))

      restore_version(1)

      expect(response.status).to eq(403)
      expect(query.reload.sql).to eq("SELECT 2")
    end
  end
end
