# frozen_string_literal: true

RSpec.describe "Multisite SiteSettings", type: :multisite do
  def cache(name, namespace: true)
    DistributedCache.new(name, namespace: namespace)
  end

  context "without namespace" do
    let(:cache1) { cache("test", namespace: false) }

    it "does share a global state between multisite" do
      cache1["default"] = true

      expect(cache1.hash).to eq("default" => true)

      test_multisite_connection("second") do
        message =
          MessageBus
            .track_publish(DistributedCache::Manager::CHANNEL_NAME) { cache1["second"] = true }
            .first

        expect(message.data[:hash_key]).to eq("test")
        expect(message.data[:op]).to eq(:set)
        expect(message.data[:key]).to eq("second")
        expect(message.data[:value]).to eq(true)
        expect(cache1.hash).to eq("default" => true, "second" => true)
      end

      expect(cache1.hash).to eq("default" => true, "second" => true)
    end
  end

  context "with namespace" do
    let(:cache1) { cache("test", namespace: true) }

    it "does not share a state between multisite" do
      cache1["default"] = true

      expect(cache1.hash).to eq("default" => true)

      test_multisite_connection("second") do
        message =
          MessageBus
            .track_publish(DistributedCache::Manager::CHANNEL_NAME) { cache1["second"] = true }
            .first

        expect(message.data[:hash_key]).to eq("test")
        expect(message.data[:op]).to eq(:set)
        expect(message.data[:key]).to eq("second")
        expect(message.data[:value]).to eq(true)
        expect(cache1.hash).to eq("second" => true)
      end

      expect(cache1.hash).to eq("default" => true)
    end

    it "clears all site buckets locally without publishing via clear_local!" do
      cache1["default"] = true
      test_multisite_connection("second") { cache1["second"] = true }

      messages =
        MessageBus.track_publish(DistributedCache::Manager::CHANNEL_NAME) { cache1.clear_local! }

      expect(messages).to be_empty
      expect(cache1.hash).to be_empty
      test_multisite_connection("second") { expect(cache1.hash).to be_empty }
    end
  end
end
