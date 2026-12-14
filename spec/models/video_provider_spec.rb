# frozen_string_literal: true

RSpec.describe VideoProvider do
  describe "validations and storage_mode" do
    def cleanup_job_for(provider)
      {
        "class" => "Jobs::DeleteVideoAssetStorage",
        "args" => [
          {
            "video_provider_id" => provider.id,
            "external_asset_id" => "mux_asset_1",
            "current_site_id" => RailsMultisite::ConnectionManagement.current_db,
          },
        ],
      }
    end

    it "automatically derives storage_mode from registered adapter" do
      provider =
        described_class.create!(
          name: "Self-Hosted FFmpeg",
          adapter: "remote_transcoder",
          config: {
            "worker_url" => "https://transcoder.example.com",
          },
        )
      expect(provider.storage_mode_discourse_store?).to eq(true)

      managed = described_class.create!(name: "Mux Prod", adapter: "mux", config: {})
      expect(managed.storage_mode_provider_managed?).to eq(true)
    end

    it "keeps its adapter while videos migrated away are still to be removed from it" do
      provider = described_class.create!(name: "Old", adapter: "mux")
      scheduled = Sidekiq::ScheduledSet.new
      scheduled.schedule(1.hour.from_now.to_f, cleanup_job_for(provider))

      provider.adapter = "bunny_stream"

      expect(provider).not_to be_valid
      expect(provider.errors[:adapter]).to contain_exactly(
        I18n.t("video_platform.errors.adapter_has_cleanup_pending"),
      )
    ensure
      scheduled&.clear
    end

    it "keeps its adapter while a removal that failed is still to be tried again" do
      provider = described_class.create!(name: "Old", adapter: "mux")
      retries = Sidekiq::RetrySet.new
      retries.schedule(10.minutes.from_now.to_f, cleanup_job_for(provider))

      provider.adapter = "bunny_stream"

      expect(provider).not_to be_valid
      expect(provider.errors[:adapter]).to contain_exactly(
        I18n.t("video_platform.errors.adapter_has_cleanup_pending"),
      )
    ensure
      retries&.clear
    end

    it "keeps its adapter while a removal is queued" do
      provider = described_class.create!(name: "Old", adapter: "mux")
      queue = Sidekiq::Queue.new("low")
      Sidekiq.redis do |redis|
        redis.lpush("queue:low", cleanup_job_for(provider).merge("queue" => "low").to_json)
      end

      provider.adapter = "bunny_stream"

      expect(provider).not_to be_valid
      expect(provider.errors[:adapter]).to contain_exactly(
        I18n.t("video_platform.errors.adapter_has_cleanup_pending"),
      )
    ensure
      queue&.clear
    end

    it "rejects unregistered adapters" do
      provider = described_class.new(name: "Bad", adapter: "nonexistent")
      expect(provider.valid?).to eq(false)
      expect(provider.errors[:adapter]).to be_present
    end

    it "allows plugins to register custom adapters" do
      custom_adapter = Class.new(VideoPlatform::Adapters::BaseAdapter)
      DiscoursePluginRegistry.video_provider_adapters["custom_plugin_video"] = custom_adapter

      provider = described_class.create!(name: "Custom", adapter: "custom_plugin_video")
      expect(provider.adapter_instance).to be_a(custom_adapter)
    ensure
      DiscoursePluginRegistry.video_provider_adapters.delete("custom_plugin_video")
    end

    it "requires non-negative retention days for archive and delete policies" do
      provider =
        described_class.new(
          name: "Prune Test",
          adapter: "remote_transcoder",
          source_retention_policy: :delete_after_days,
          source_retention_days: nil,
        )
      expect(provider.valid?).to eq(false)
      expect(provider.errors[:source_retention_days]).to be_present

      provider.source_retention_days = 0
      expect(provider.valid?).to eq(true)
    end
  end

  describe "credentials and seeded providers" do
    it "keeps credentials and merges updates without clobbering existing keys" do
      provider =
        described_class.create!(
          name: "Mux",
          adapter: "mux",
          credentials: {
            token_id: "tid_123",
            token_secret: "super_secret_xyz",
          },
        )

      reloaded = described_class.find(provider.id)
      expect(reloaded.inspect).not_to include("super_secret_xyz")
      expect(reloaded.credentials[:token_id]).to eq("tid_123")
      expect(reloaded.credentials[:token_secret]).to eq("super_secret_xyz")
      expect(reloaded.configured_credential_keys).to contain_exactly("token_id", "token_secret")

      reloaded.merge_credentials!(webhook_secret: "whsec_999", token_secret: "")
      reloaded.save!

      expect(described_class.find(provider.id).credentials).to include(
        "token_id" => "tid_123",
        "token_secret" => "super_secret_xyz",
        "webhook_secret" => "whsec_999",
      )
    end

    it "resolves seeded negative-ID provider credentials from ENV" do
      seeded =
        described_class.create!(
          id: -1,
          name: "Discourse Official Video",
          adapter: "remote_transcoder",
          is_default: true,
        )

      expect(seeded.seeded?).to eq(true)

      begin
        ENV["DISCOURSE_VIDEO_SEEDED_PROVIDER_CREDENTIALS_1"] = {
          shared_secret: "env_secret_123",
        }.to_json
        expect(seeded.credentials[:shared_secret]).to eq("env_secret_123")
      ensure
        ENV.delete("DISCOURSE_VIDEO_SEEDED_PROVIDER_CREDENTIALS_1")
      end
    end
  end

  describe ".set_as_default!" do
    it "atomically switches the default provider" do
      p1 = described_class.create!(name: "P1", adapter: "remote_transcoder", is_default: true)
      p2 = described_class.create!(name: "P2", adapter: "mux", is_default: false, enabled: false)

      p2.set_as_default!

      expect(p1.reload.is_default?).to eq(false)
      expect(p2.reload.is_default?).to eq(true)
      expect(p2.enabled?).to eq(true)
      expect(described_class.default_provider).to eq(p2)
    end
  end

  describe ".active_for_ingest" do
    it "returns nil when secure_uploads is enabled" do
      provider = described_class.create!(name: "P1", adapter: "remote_transcoder", is_default: true)
      SiteSetting.video_platform_enabled = true
      SiteSetting.stubs(:secure_uploads?).returns(false)
      expect(described_class.active_for_ingest).to eq(provider)

      SiteSetting.stubs(:secure_uploads?).returns(true)
      expect(described_class.active_for_ingest).to be_nil
    end
  end

  it "validates adapter config hostnames and ids on save" do
    cf =
      described_class.new(
        name: "Bad CF",
        adapter: "cloudflare_stream",
        config: {
          "account_id" => "bad/account",
          "customer_subdomain" => "cdn.example.com/path",
        },
      )
    expect(cf).not_to be_valid
    expect(cf.errors[:config]).to be_present
  end

  it "does not allow a disabled provider to be marked default" do
    provider =
      described_class.new(
        name: "Disabled Default",
        adapter: "remote_transcoder",
        enabled: false,
        is_default: true,
      )
    expect(provider).not_to be_valid
    expect(provider.errors[:is_default]).to be_present
  end
end
