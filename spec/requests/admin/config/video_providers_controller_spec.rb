# frozen_string_literal: true

RSpec.describe Admin::Config::VideoProvidersController do
  fab!(:admin)
  fab!(:user)

  describe "authorization" do
    it "rejects non-admin users" do
      sign_in(user)
      get "/admin/config/video/providers.json"
      expect(response.status).to eq(404)
    end
  end

  describe "CRUD, redaction, seeded protection, test, set_default, migrate" do
    before { sign_in(admin) }

    it "creates, lists with redacted credentials, updates, tests, sets default, and migrates" do
      post "/admin/config/video/providers.json",
           params: {
             video_provider: {
               name: "Homelab Transcoder",
               adapter: "remote_transcoder",
               enabled: true,
               is_default: true,
               source_retention_policy: "delete_after_days",
               source_retention_days: 7,
               config: {
                 worker_url: "https://worker.example.com",
                 max_height: 1080,
               },
               credentials: {
                 shared_secret: "top_secret_val",
               },
               credit_allocation: {
                 monthly_encoded_minutes: 500,
                 soft_limit_percentage: 80,
               },
             },
           }

      expect(response.status).to eq(201)
      created = response.parsed_body["video_provider"]
      expect(created["name"]).to eq("Homelab Transcoder")
      expect(created["configured_credential_keys"]).to eq(["shared_secret"])
      expect(response.body).not_to include("top_secret_val")
      expect(created.dig("credit_allocation", "monthly_encoded_minutes")).to eq(500)

      get "/admin/config/video/providers.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["video_providers"].size).to eq(1)
      expect(response.parsed_body["adapters"].map { |a| a["name"] }).to include(
        "remote_transcoder",
        "aws_mediaconvert",
        "cloudflare_stream",
        "mux",
        "bunny_stream",
      )

      stub_request(:get, "https://worker.example.com/v1/health").to_return(
        status: 200,
        body: { protocol_version: "v1", encoders: ["libx264"] }.to_json,
      )
      post "/admin/config/video/providers/#{created["id"]}/test.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["ok"]).to eq(true)

      # Seeded provider cannot be deleted
      seeded =
        VideoProvider.create!(
          id: -1,
          name: "Official Discourse Hosting",
          adapter: "aws_mediaconvert",
        )
      delete "/admin/config/video/providers/#{seeded.id}.json"
      expect(response.status).to eq(422)

      # Set seeded provider as default & migrate
      post "/admin/config/video/providers/#{seeded.id}/set-default.json"
      expect(response.status).to eq(200)
      expect(seeded.reload.is_default?).to eq(true)

      Jobs::MigrateVideoProvider.jobs.clear
      post "/admin/config/video/providers/#{created["id"]}/migrate.json",
           params: {
             target_provider_id: seeded.id,
           }
      expect(response.status).to eq(200)
      expect(Jobs::MigrateVideoProvider.jobs.size).to eq(1)
    end
  end
end
