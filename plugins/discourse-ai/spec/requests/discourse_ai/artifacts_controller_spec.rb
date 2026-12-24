# frozen_string_literal: true

RSpec.describe DiscourseAi::ArtifactsController do
  fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:other_member) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:authoring_group) { Fabricate(:group, users: [author, other_member]) }
  fab!(:own_post) { Fabricate(:post, user: author) }
  fab!(:other_post) { Fabricate(:post, user: other_member) }
  fab!(:artifact) do
    Fabricate(:ai_artifact, user: author, post: own_post, html: "<p>base</p>", css: "a {}", js: "")
  end
  fab!(:other_artifact) { Fabricate(:ai_artifact, user: other_member, post: other_post) }

  before do
    enable_current_plugin
    SiteSetting.ai_artifact_authoring_allowed_groups = authoring_group.id.to_s
  end

  def create_params(overrides = {})
    { ai_artifact: { post_id: own_post.id, name: "Mockup", html: "<p>hi</p>" }.merge(overrides) }
  end

  describe "#create" do
    it "requires login" do
      post "/discourse-ai/artifacts.json", params: create_params

      expect(response.status).to eq(403)
    end

    it "returns 403 to users outside the authoring groups" do
      sign_in(Fabricate(:user, refresh_auto_groups: true))

      post "/discourse-ai/artifacts.json", params: create_params

      expect(response.status).to eq(403)
    end

    it "creates an artifact owned by the current user without editing the post" do
      sign_in(author)

      expect { post "/discourse-ai/artifacts.json", params: create_params }.not_to change {
        own_post.reload.raw
      }

      expect(response.status).to eq(201)
      created = AiArtifact.find(response.parsed_body["id"])
      expect(created).to have_attributes(user_id: author.id, post_id: own_post.id, metadata: nil)
      expect(response.parsed_body).to eq(
        "id" => created.id,
        "name" => "Mockup",
        "version" => 0,
        "html" => "<p>hi</p>",
        "css" => nil,
        "js" => nil,
        "shortcode" => "[ai-artifact id=\"#{created.id}\"]",
      )
    end

    it "lets admins author on their own posts without an authoring group" do
      SiteSetting.ai_artifact_authoring_allowed_groups = ""
      admin = Fabricate(:admin)
      sign_in(admin)

      post "/discourse-ai/artifacts.json",
           params: create_params(post_id: Fabricate(:post, user: admin).id)

      expect(response.status).to eq(201)
    end

    it "rejects privileged and unknown attributes" do
      sign_in(author)

      expect {
        post "/discourse-ai/artifacts.json", params: create_params(user_id: other_member.id)
        expect(response.status).to eq(400)

        post "/discourse-ai/artifacts.json", params: create_params(metadata: { public: true })
        expect(response.status).to eq(400)
      }.not_to change { AiArtifact.count }
    end

    it "rejects values that are not strings or integers of the expected shape" do
      sign_in(author)
      json_headers = { "CONTENT_TYPE" => "application/json" }

      post "/discourse-ai/artifacts.json", params: create_params.to_json, headers: json_headers
      expect(response.status).to eq(201)

      [
        { html: true },
        { html: %w[a b] },
        { css: { nested: "x" } },
        { name: 42 },
        { name: " " },
        { post_id: "1.5" },
        { post_id: -own_post.id },
        { post_id: nil },
      ].each do |overrides|
        post "/discourse-ai/artifacts.json",
             params: create_params(overrides).to_json,
             headers: json_headers
        expect(response.status).to eq(400), "expected 400 for #{overrides.inspect}"
      end

      post "/discourse-ai/artifacts.json",
           params: create_params(js: fixture_file_upload(file_from_fixtures("logo.png")))
      expect(response.status).to eq(400)

      expect(AiArtifact.where(user: author).count).to eq(2)
    end

    it "returns identical 404s for missing posts and posts the user cannot author on" do
      sign_in(author)

      post "/discourse-ai/artifacts.json", params: create_params(post_id: other_post.id)
      not_owned_body = response.body
      expect(response.status).to eq(404)

      post "/discourse-ai/artifacts.json", params: create_params(post_id: Post.maximum(:id) + 1)
      expect(response.status).to eq(404)
      expect(response.body).to eq(not_owned_body)
    end

    it "returns validation errors for oversized source" do
      sign_in(author)

      post "/discourse-ai/artifacts.json", params: create_params(html: "x" * 65_536)

      expect(response.status).to eq(422)
      expect(AiArtifact.where(user: author).count).to eq(1)
    end

    it "rate limits writes" do
      RateLimiter.enable
      sign_in(author)
      stub_const(DiscourseAi::ArtifactsController, :MAX_WRITES_PER_MINUTE, 1) do
        post "/discourse-ai/artifacts.json", params: create_params
        expect(response.status).to eq(201)

        post "/discourse-ai/artifacts.json", params: create_params
        expect(response.status).to eq(429)
      end
    end
  end

  describe "#show" do
    it "returns the latest version's source to the author" do
      artifact.create_new_version(html: "<p>v1</p>")
      sign_in(author)

      get "/discourse-ai/artifacts/#{artifact.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "version" => 1,
        "html" => "<p>v1</p>",
        "css" => "a {}",
        "shortcode" => "[ai-artifact id=\"#{artifact.id}\" version=\"1\"]",
      )
    end

    it "returns identical 404s for missing artifacts and other members' artifacts" do
      sign_in(author)

      get "/discourse-ai/artifacts/#{other_artifact.id}.json"
      expect(response.status).to eq(404)
      not_owned_body = response.body

      get "/discourse-ai/artifacts/#{AiArtifact.maximum(:id) + 1}.json"
      expect(response.status).to eq(404)
      expect(response.body).to eq(not_owned_body)
    end
  end

  describe "#create_version" do
    before { sign_in(author) }

    it "appends a version from the latest source, applying partial changes" do
      artifact.create_new_version(html: "<p>v1</p>", css: "v1 {}", js: "v1()")

      post "/discourse-ai/artifacts/#{artifact.id}/versions.json",
           params: {
             ai_artifact: {
               base_version: 1,
               html: "<p>v2</p>",
               js: "",
             },
           }

      expect(response.status).to eq(201)
      expect(response.parsed_body).to include(
        "version" => 2,
        "html" => "<p>v2</p>",
        "css" => "v1 {}",
        "js" => "",
        "shortcode" => "[ai-artifact id=\"#{artifact.id}\" version=\"2\"]",
      )
      expect(artifact.reload.html).to eq("<p>base</p>")
    end

    it "returns 409 for a stale base version" do
      artifact.create_new_version(html: "<p>v1</p>")

      expect {
        post "/discourse-ai/artifacts/#{artifact.id}/versions.json",
             params: {
               ai_artifact: {
                 base_version: 0,
                 html: "<p>late</p>",
               },
             }
      }.not_to change { artifact.versions.count }

      expect(response.status).to eq(409)
    end

    def expect_revision_hidden_after_lookup
      params = { ai_artifact: { base_version: 0, html: "x" } }
      post "/discourse-ai/artifacts/#{AiArtifact.maximum(:id) + 1}/versions.json", params: params
      expect(response.status).to eq(404)
      missing_body = response.body

      # Preserve the object from lookup while a separate writer changes its row.
      snapshot = AiArtifact.find(artifact.id)
      AiArtifact.expects(:find_by).with(id: artifact.id.to_s).returns(snapshot)
      yield

      expect {
        post "/discourse-ai/artifacts/#{artifact.id}/versions.json", params: params
      }.not_to change { artifact.versions.count }
      expect(response.status).to eq(404)
      expect(response.body).to eq(missing_body)
    end

    it "returns the missing-artifact response if ownership changes after lookup" do
      expect_revision_hidden_after_lookup { artifact.update!(user: other_member) }
    end

    it "returns the missing-artifact response rather than a conflict if the source post changes" do
      artifact.create_new_version(html: "v1")
      expect_revision_hidden_after_lookup { artifact.update!(post: other_post) }
    end

    it "rejects renames, reassignment and malformed versions" do
      [
        { base_version: 0, html: "x", name: "Renamed" },
        { base_version: 0, html: "x", post_id: other_post.id },
        { base_version: -1, html: "x" },
        { base_version: "abc", html: "x" },
        { html: "x" },
        { base_version: 0 },
      ].each do |attrs|
        post "/discourse-ai/artifacts/#{artifact.id}/versions.json", params: { ai_artifact: attrs }
        expect(response.status).to eq(400), "expected 400 for #{attrs.inspect}"
      end

      expect(artifact.reload.versions.count).to eq(0)
      expect(artifact).to have_attributes(name: artifact.name, post_id: own_post.id)
    end

    it "returns 404 without writing for another member's artifact" do
      expect {
        post "/discourse-ai/artifacts/#{other_artifact.id}/versions.json",
             params: {
               ai_artifact: {
                 base_version: 0,
                 html: "x",
               },
             }
      }.not_to change { AiArtifactVersion.count }

      expect(response.status).to eq(404)
    end

    it "returns validation errors for oversized source" do
      post "/discourse-ai/artifacts/#{artifact.id}/versions.json",
           params: {
             ai_artifact: {
               base_version: 0,
               html: "x" * 65_536,
             },
           }

      expect(response.status).to eq(422)
      expect(artifact.versions.count).to eq(0)
    end
  end
end
