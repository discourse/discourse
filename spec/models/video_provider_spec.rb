# frozen_string_literal: true

RSpec.describe VideoProvider do
  describe "validations and storage_mode" do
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

  describe "encrypted credentials and seeded providers" do
    it "encrypts credentials at rest and merges updates without clobbering existing keys" do
      provider =
        described_class.create!(
          name: "Mux",
          adapter: "mux",
          credentials: {
            token_id: "tid_123",
            token_secret: "super_secret_xyz",
          },
        )

      expect(provider.encrypted_credentials).to be_present
      expect(provider.encrypted_credentials).not_to include("super_secret_xyz")

      reloaded = described_class.find(provider.id)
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
end
