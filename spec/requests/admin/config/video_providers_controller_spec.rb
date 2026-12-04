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

  describe "#create" do
    before { sign_in(admin) }

    let(:provider_params) do
      {
        name: "Homelab",
        adapter: "remote_transcoder",
        config: {
          worker_url: " https://worker.example.com ",
          max_height: "720",
          crf: "",
          video_codecs: "h264, av1",
          fallback_mp4_enabled: "false",
          another_adapter_key: "left over",
        },
        credentials: {
          shared_secret: "top_secret_val",
        },
      }
    end

    it "stores config in the types the adapter declares and drops blank and unknown keys" do
      post "/admin/config/video/providers.json", params: { video_provider: provider_params }

      expect(response.status).to eq(201)
      expect(VideoProvider.last.config).to eq(
        "worker_url" => "https://worker.example.com",
        "max_height" => 720,
        "video_codecs" => %w[h264 av1],
        "fallback_mp4_enabled" => false,
      )
    end

    it "rejects a provider without its required config" do
      provider_params[:config][:worker_url] = ""

      post "/admin/config/video/providers.json", params: { video_provider: provider_params }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("worker_url")
      expect(VideoProvider.exists?(name: "Homelab")).to eq(false)
    end

    it "rejects a provider without its required credentials" do
      post "/admin/config/video/providers.json",
           params: {
             video_provider: provider_params.except(:credentials),
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include("shared_secret")
    end

    it "leaves the encoding allowance unlimited when it is zero" do
      provider_params[:credit_allocation] = { monthly_encoded_minutes: 0 }

      post "/admin/config/video/providers.json", params: { video_provider: provider_params }

      expect(response.status).to eq(201)
      expect(response.parsed_body.dig("video_provider", "credit_allocation")).to eq(nil)
    end
  end

  describe "#destroy" do
    fab!(:provider) { VideoProvider.create!(name: "Homelab", adapter: "remote_transcoder") }

    before { sign_in(admin) }

    it "removes a provider whose videos are gone, along with the record of its encodes" do
      VideoUsageEvent.create!(video_provider: provider, duration_seconds: 30, created_at: 1.day.ago)

      delete "/admin/config/video/providers/#{provider.id}.json"

      expect(response.status).to eq(200)
      expect(VideoProvider.exists?(provider.id)).to eq(false)
      expect(VideoUsageEvent.where(video_provider_id: provider.id)).to be_empty
    end

    it "keeps a provider that still has videos" do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:video_asset, video_provider: provider)

      delete "/admin/config/video/providers/#{provider.id}.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("video_platform.errors.cannot_delete_provider_with_videos"),
      )
      expect(VideoProvider.exists?(provider.id)).to eq(true)
    end

    it "keeps a provider that videos migrated away are still to be removed from" do
      scheduled = Sidekiq::ScheduledSet.new
      scheduled.schedule(
        1.hour.from_now.to_f,
        "class" => "Jobs::DeleteVideoAssetStorage",
        "args" => [
          {
            "video_provider_id" => provider.id,
            "external_asset_id" => "mux_asset_1",
            "current_site_id" => RailsMultisite::ConnectionManagement.current_db,
          },
        ],
      )

      delete "/admin/config/video/providers/#{provider.id}.json"

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to contain_exactly(
        I18n.t("video_platform.errors.cannot_delete_provider_during_cleanup"),
      )
      expect(VideoProvider.exists?(provider.id)).to eq(true)
    ensure
      scheduled.clear
    end
  end

  describe "#update" do
    before { sign_in(admin) }

    fab!(:provider) do
      VideoProvider.create!(
        name: "Homelab",
        adapter: "remote_transcoder",
        config: {
          "worker_url" => "https://worker.example.com",
          "storyboard_enabled" => false,
        },
        credentials: {
          "shared_secret" => "top_secret_val",
        },
      )
    end

    it "keeps the stored credentials when none are submitted" do
      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              name: "Renamed",
              config: {
                worker_url: "https://worker.example.com",
              },
              credentials: {
                shared_secret: "",
              },
            },
          }

      expect(response.status).to eq(200)
      expect(provider.reload).to have_attributes(
        name: "Renamed",
        credentials: {
          "shared_secret" => "top_secret_val",
        },
      )
    end

    it "replaces the config and credentials when the adapter changes" do
      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              adapter: "bunny_stream",
              config: {
                library_id: "1234",
                cdn_hostname: "vz-abc.b-cdn.net",
                worker_url: "https://worker.example.com",
              },
              credentials: {
                api_key: "bunny_key",
              },
            },
          }

      expect(response.status).to eq(200)
      expect(provider.reload).to have_attributes(
        config: {
          "library_id" => "1234",
          "cdn_hostname" => "vz-abc.b-cdn.net",
        },
        credentials: {
          "api_key" => "bunny_key",
        },
      )
    end

    it "keeps the adapter of a provider that has videos" do
      SiteSetting.authorized_extensions = "mp4"
      Fabricate(:video_asset, video_provider: provider)

      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              adapter: "bunny_stream",
              config: {
                library_id: "1234",
                cdn_hostname: "vz-abc.b-cdn.net",
              },
              credentials: {
                api_key: "bunny_key",
              },
            },
          }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].first).to include(
        I18n.t("video_platform.errors.adapter_has_videos"),
      )
      expect(provider.reload).to have_attributes(
        adapter: "remote_transcoder",
        credentials: {
          "shared_secret" => "top_secret_val",
        },
      )
    end

    it "requires the new adapter's credentials when the adapter changes" do
      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              adapter: "bunny_stream",
              config: {
                library_id: "1234",
                cdn_hostname: "vz-abc.b-cdn.net",
              },
            },
          }

      expect(response.status).to eq(422)
      expect(provider.reload.adapter).to eq("remote_transcoder")
    end

    it "keeps config the form does not manage" do
      provider.update!(config: provider.config.merge("ladder_heights" => [360, 720]))

      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              config: {
                worker_url: "https://other.example.com",
              },
            },
          }

      expect(provider.reload.config).to eq(
        "worker_url" => "https://other.example.com",
        "ladder_heights" => [360, 720],
      )
    end

    it "lifts an encoding allowance when it is set back to zero" do
      provider.create_video_credit_allocation!(monthly_encoded_minutes: 500)

      put "/admin/config/video/providers/#{provider.id}.json",
          params: {
            video_provider: {
              name: provider.name,
              credit_allocation: {
                monthly_encoded_minutes: 0,
              },
            },
          }

      expect(response.status).to eq(200)
      expect(provider.reload.within_credit_quota?).to eq(true)
      expect(provider.video_credit_allocation.monthly_encoded_minutes).to eq(0)
    end
  end
end
