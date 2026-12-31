# frozen_string_literal: true

RSpec.describe DistributedCache do
  let(:cache) { described_class.new("mytest") }

  it "can defer_get_set" do
    messages =
      MessageBus.track_publish("/distributed_hash") { cache.defer_get_set("key") { "value" } }
    expect(messages.size).to eq(1)
    expect(cache["key"]).to eq("value")
  end

  it "works correctly for nil values" do
    block_called_counter = 0
    messages =
      MessageBus.track_publish("/distributed_hash") do
        2.times do
          cache.defer_get_set("key") do
            block_called_counter += 1
            nil
          end
        end
      end

    expect(block_called_counter).to eq(1)
    expect(messages.size).to eq(1)
    expect(cache["key"]).to eq(nil)
  end

  it "expires fetch_local entries after the monotonic TTL" do
    now = 100.0
    Process.stubs(:clock_gettime).with(Process::CLOCK_MONOTONIC).returns(now)

    calls = 0
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { calls += 1 }).to eq(1)
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { calls += 1 }).to eq(1)

    Process.stubs(:clock_gettime).with(Process::CLOCK_MONOTONIC).returns(now + 61.0)
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { calls += 1 }).to eq(2)
  end

  it "bypasses reading and writing fetch_local while dirty in a rolled back savepoint" do
    cache.fetch_local("k", ttl_seconds: 60.0) { "committed" }

    ActiveRecord::Base.transaction(requires_new: true) do
      cache.clear
      expect(cache.fetch_local("k", ttl_seconds: 60.0) { "uncommitted_1" }).to eq("uncommitted_1")
      expect(cache.fetch_local("k", ttl_seconds: 60.0) { "uncommitted_2" }).to eq("uncommitted_2")
      raise ActiveRecord::Rollback
    end

    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "rebuilt" }).to eq("committed")
  end

  it "bypasses fetch_local across committed inner savepoints until the outer transaction settles" do
    cache.fetch_local("k", ttl_seconds: 60.0) { "initial" }

    ActiveRecord::Base.transaction(requires_new: true) do
      ActiveRecord::Base.transaction(requires_new: true) { cache.clear }
      expect(cache.fetch_local("k", ttl_seconds: 60.0) { "after_inner_commit" }).to eq(
        "after_inner_commit",
      )
    end

    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "rebuilt" }).to eq("rebuilt")
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "subsequent" }).to eq("rebuilt")
  end

  it "handles a concurrent clear during fetch_local without raising or returning nil" do
    [60.0, nil].each do |ttl_seconds|
      cache.clear_local!
      cache.fetch_local("k", ttl_seconds:) { "cached" }
      store = cache.hash
      original_fetch = store.method(:fetch)
      cleared = false

      allow(store).to receive(:fetch) do |*args, **kwargs, &blk|
        if !cleared
          cleared = true
          store.clear
        end
        original_fetch.call(*args, **kwargs, &blk)
      end

      expect(cache.fetch_local("k", ttl_seconds:) { "rebuilt" }).to eq("rebuilt")
    end
  end

  it "bypasses ActiveRecord query cache when filling fetch_local" do
    email = "cached@example.com"

    ActiveRecord::Base.cache do
      expect(ScreenedEmail.exists?(email:)).to eq(false)
      DB.exec(
        "INSERT INTO screened_emails (email, action_type, created_at, updated_at) VALUES (:email, :action, NOW(), NOW())",
        email:,
        action: ScreenedEmail.actions[:block],
      )

      result = cache.fetch_local("exists", ttl_seconds: 60.0) { ScreenedEmail.exists?(email:) }
      expect(result).to eq(true)
    end
  end

  it "returns plain values when mixing ttl_seconds and non-ttl fetch_local reads on the same key" do
    expect(cache.fetch_local("mixed", ttl_seconds: 60.0) { "cached" }).to eq("cached")
    expect(cache.fetch_local("mixed") { "rebuilt" }).to eq("cached")

    cache.clear_local!
    expect(cache.fetch_local("mixed") { "permanent" }).to eq("permanent")
    expect(cache.fetch_local("mixed", ttl_seconds: 60.0) { "rebuilt" }).to eq("permanent")
  end
end
