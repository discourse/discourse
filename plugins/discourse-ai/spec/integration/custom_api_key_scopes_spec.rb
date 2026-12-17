# frozen_string_literal: true

describe "API keys scoped to ai#manage_artifacts" do
  before { SiteSetting.discourse_ai_enabled = true }

  fab!(:admin)
  fab!(:topic_post, :post)
  fab!(:ai_artifact)
  fab!(:other_ai_artifact, :ai_artifact)

  let(:api_key) do
    key = ApiKey.create!
    ApiKeyScope.create!(resource: "ai", action: "manage_artifacts", api_key_id: key.id)
    key
  end

  let(:restricted_api_key) do
    key = ApiKey.create!
    ApiKeyScope.create!(
      resource: "ai",
      action: "manage_artifacts",
      api_key_id: key.id,
      allowed_parameters: {
        "id" => [ai_artifact.id.to_s],
      },
    )
    key
  end

  let(:headers) { { "Api-Key" => api_key.key, "Api-Username" => admin.username } }
  let(:restricted_headers) do
    { "Api-Key" => restricted_api_key.key, "Api-Username" => admin.username }
  end

  it "can list artifacts" do
    get "/admin/plugins/discourse-ai/ai-artifacts.json", headers: headers
    expect(response.status).to eq(200)
  end

  it "can show an artifact" do
    get "/admin/plugins/discourse-ai/ai-artifacts/#{ai_artifact.id}.json", headers: headers
    expect(response.status).to eq(200)
  end

  it "can create an artifact" do
    post "/admin/plugins/discourse-ai/ai-artifacts.json",
         headers: headers,
         params: {
           ai_artifact: {
             user_id: admin.id,
             post_id: topic_post.id,
             name: "Test Artifact",
             html: "<div>hello</div>",
           },
         }
    expect(response.status).to eq(201)
  end

  it "can update an artifact" do
    put "/admin/plugins/discourse-ai/ai-artifacts/#{ai_artifact.id}.json",
        headers: headers,
        params: {
          ai_artifact: {
            name: "Updated Name",
          },
        }
    expect(response.status).to eq(200)
  end

  it "can destroy an artifact" do
    delete "/admin/plugins/discourse-ai/ai-artifacts/#{ai_artifact.id}.json", headers: headers
    expect(response.status).to eq(204)
  end

  it "enforces artifact IDs from the path and denies collection routes when restricted" do
    get "/admin/plugins/discourse-ai/ai-artifacts/#{ai_artifact.id}.json",
        headers: restricted_headers
    expect(response.status).to eq(200)

    get "/admin/plugins/discourse-ai/ai-artifacts/#{other_ai_artifact.id}.json",
        headers: restricted_headers,
        params: {
          id: ai_artifact.id,
        }
    expect(response.status).to eq(404)

    get "/admin/plugins/discourse-ai/ai-artifacts.json", headers: restricted_headers
    expect(response.status).to eq(404)
  end

  it "cannot access unrelated endpoints" do
    get "/latest.json", headers: headers
    expect(response.status).to eq(403)
  end
end

describe "API keys scoped to ai#author_artifacts" do
  fab!(:bot) { Fabricate(:bot, refresh_auto_groups: true) }
  fab!(:authoring_group) { Fabricate(:group, users: [bot]) }
  fab!(:viewer) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:post).topic }
  fab!(:bot_post) { Fabricate(:post, topic: topic, user: bot) }
  fab!(:bot_artifact) { Fabricate(:ai_artifact, user: bot, post: bot_post) }
  fab!(:other_bot_artifact) { Fabricate(:ai_artifact, user: bot, post: bot_post) }

  before do
    enable_current_plugin
    SiteSetting.ai_artifact_authoring_allowed_groups = authoring_group.id.to_s
  end

  def scoped_headers(scopes, user: bot, allowed_parameters: {})
    key =
      ApiKey.create!(
        user: user,
        scope_mode: :granular,
        api_key_scopes:
          scopes.map do |resource, action|
            ApiKeyScope.new(
              resource: resource,
              action: action,
              allowed_parameters: allowed_parameters,
            )
          end,
      )
    { "Api-Key" => key.key, "Api-Username" => user.username }
  end

  let(:headers) { scoped_headers([%w[ai author_artifacts], %w[topics write], %w[posts edit]]) }

  def revise(artifact, base_version, html, headers:)
    post "/discourse-ai/artifacts/#{artifact.id}/versions.json",
         params: {
           ai_artifact: {
             base_version: base_version,
             html: html,
           },
         },
         headers: headers
  end

  it "lets a non-staff bot reply, attach a mockup and revise it" do
    post "/posts.json", params: { topic_id: topic.id, raw: "Here is a mockup" }, headers: headers
    expect(response.status).to eq(200)
    reply_id = response.parsed_body["id"]

    post "/discourse-ai/artifacts.json",
         params: {
           ai_artifact: {
             post_id: reply_id,
             name: "Mockup",
             html: "<p>first draft</p>",
           },
         },
         headers: headers
    expect(response.status).to eq(201)
    artifact = AiArtifact.find(response.parsed_body["id"])

    put "/posts/#{reply_id}.json",
        params: {
          post: {
            raw: "Here is a mockup\n\n#{response.parsed_body["shortcode"]}",
          },
        },
        headers: headers
    expect(response.status).to eq(200)

    revise(artifact, 0, "<p>second draft</p>", headers: headers)
    expect(response.status).to eq(201)
    shortcode = response.parsed_body["shortcode"]

    put "/posts/#{reply_id}.json",
        params: {
          post: {
            raw: "Here is a mockup\n\n#{shortcode}",
          },
        },
        headers: headers
    expect(response.status).to eq(200)
    expect(Post.find(reply_id).cooked).to include('data-ai-artifact-version="1"')

    sign_in(viewer)
    get "/discourse-ai/ai-bot/artifacts/#{artifact.id}/1"
    expect(response.body).to include("second draft")
    get "/discourse-ai/ai-bot/artifacts/#{artifact.id}"
    expect(response.body).to include("first draft")
  end

  it "keeps a PM mockup hidden from nonparticipants" do
    pm = Fabricate(:private_message_topic, user: viewer, recipient: bot)
    pm_post = Fabricate(:post, topic: pm, user: bot)

    post "/discourse-ai/artifacts.json",
         params: {
           ai_artifact: {
             post_id: pm_post.id,
             name: "Private",
             html: "<p>private draft</p>",
           },
         },
         headers: headers
    expect(response.status).to eq(201)

    artifact_id = response.parsed_body.fetch("id")
    artifact_url = "/discourse-ai/ai-bot/artifacts/#{artifact_id}"

    sign_in(viewer)
    get artifact_url
    expect(response.status).to eq(200)
    expect(response.body).to include("private draft")

    sign_in(Fabricate(:user))
    get artifact_url
    expect(response.status).to eq(404)
  end

  it "stops working when the bot is removed from the group mid-flow" do
    revise(bot_artifact, 0, "<p>v1</p>", headers: headers)
    expect(response.status).to eq(201)

    authoring_group.remove(bot)
    revise(bot_artifact, 1, "<p>v2</p>", headers: headers)

    expect(response.status).to eq(403)
    expect(bot_artifact.versions.count).to eq(1)
  end

  it "is denied to keys without the author_artifacts scope" do
    get "/discourse-ai/artifacts/#{bot_artifact.id}.json",
        headers: scoped_headers([%w[ai manage_artifacts], %w[posts edit]])

    expect(response.status).to eq(403)
  end

  it "limits path-restricted keys to the allowed artifact IDs" do
    restricted =
      scoped_headers(
        [%w[ai author_artifacts]],
        allowed_parameters: {
          "id" => [bot_artifact.id.to_s],
        },
      )

    get "/discourse-ai/artifacts/#{bot_artifact.id}.json", headers: restricted
    expect(response.status).to eq(200)

    revise(other_bot_artifact, 0, "<p>x</p>", headers: restricted)
    expect(response.status).to eq(403)

    post "/discourse-ai/artifacts.json",
         params: {
           ai_artifact: {
             post_id: bot_post.id,
             name: "Mockup",
           },
         },
         headers: restricted
    expect(response.status).to eq(403)
    expect(other_bot_artifact.versions.count).to eq(0)
  end

  it "denies admin artifact management and unrelated endpoints even for an admin-bound key" do
    author_only = scoped_headers([%w[ai author_artifacts]], user: Fabricate(:admin))

    get "/admin/plugins/discourse-ai/ai-artifacts.json", headers: author_only
    expect(response.status).to eq(404)

    delete "/admin/plugins/discourse-ai/ai-artifacts/#{bot_artifact.id}.json", headers: author_only
    expect(response.status).to eq(404)
    expect(AiArtifact.exists?(bot_artifact.id)).to eq(true)

    get "/latest.json", headers: author_only
    expect(response.status).to eq(403)
  end
end

describe "API keys scoped to ai:run_custom_tool" do
  fab!(:admin)
  fab!(:tool) { Fabricate(:ai_tool, script: "function invoke(args) { return args.text; }") }

  before { enable_current_plugin }

  it "runs the saved tool without granting access to the tester or other tools" do
    scopes =
      ApiKeyScope.build_from_params(
        [
          { scope_id: "ai:run_custom_tool", tool_id: tool.id },
          { scope_id: "ai:list_custom_tools" },
        ],
      )
    key = ApiKey.create!(user: admin, scope_mode: :granular, api_key_scopes: scopes)
    headers = { "Api-Key" => key.key }
    path = "/admin/plugins/discourse-ai/ai-tools"

    post "#{path}/#{tool.id}/run.json", headers:, params: { arguments: { text: "hi" } }, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq("output" => "hi")

    other_tool = Fabricate(:ai_tool, name: "Other tool", script: tool.script)
    post "#{path}/#{other_tool.id}/run.json", headers: headers
    expect(response).to have_http_status(:not_found)

    get "#{path}/runnable.json", headers: headers
    expect(response.parsed_body.fetch("ai_tools")).to eq(
      [tool.as_json(only: %i[id name tool_name description parameters])],
    )

    tool.update!(enabled: false)
    get "#{path}/runnable.json", headers: headers
    expect(response.parsed_body.fetch("ai_tools")).to be_empty

    post "#{path}/#{tool.id}/test.json", headers: headers
    expect(response).to have_http_status(:not_found)
  end
end
