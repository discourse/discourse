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

  it "coerces symbol keys to strings in fetch_local" do
    calls = 0
    expect(cache.fetch_local(:k, ttl_seconds: 60.0) { calls += 1 }).to eq(1)
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { calls += 1 }).to eq(1)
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

  it "stays dirty across a rolled back sibling savepoint until the outer transaction settles" do
    ActiveRecord::Base.transaction(requires_new: true) do
      ActiveRecord::Base.transaction(requires_new: true) { cache.clear }

      ActiveRecord::Base.transaction(requires_new: true) do
        expect(cache.fetch_local("k", ttl_seconds: 60.0) { "sibling_read" }).to eq("sibling_read")
        raise ActiveRecord::Rollback
      end

      expect(cache.fetch_local("k", ttl_seconds: 60.0) { "outer_after_sibling" }).to eq(
        "outer_after_sibling",
      )
      raise ActiveRecord::Rollback
    end

    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "committed" }).to eq("committed")
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "subsequent" }).to eq("committed")
  end

  it "preserves transaction dirty protection across clear_local!" do
    ActiveRecord::Base.transaction(requires_new: true) do
      cache.clear
      cache.clear_local!
      expect(cache.fetch_local("k", ttl_seconds: 60.0) { "uncommitted" }).to eq("uncommitted")
      raise ActiveRecord::Rollback
    end

    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "committed" }).to eq("committed")
  end

  it "does not cache a fetch_local result if the block dirties the transaction" do
    ActiveRecord::Base.transaction(requires_new: true) do
      value =
        cache.fetch_local("k", ttl_seconds: 60.0) do
          cache.clear
          "uncommitted"
        end
      expect(value).to eq("uncommitted")
      raise ActiveRecord::Rollback
    end

    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "committed" }).to eq("committed")
  end

  it "does not overwrite a newer build when a clear happens mid-build" do
    stale =
      cache.fetch_local("k", ttl_seconds: 60.0) do
        cache.clear(after_commit: false)
        expect(cache.fetch_local("k", ttl_seconds: 60.0) { "fresh" }).to eq("fresh")
        "stale"
      end

    expect(stale).to eq("stale")
    expect(cache.fetch_local("k", ttl_seconds: 60.0) { "rebuilt" }).to eq("fresh")
  end

  it "clears non-namespaced caches safely via clear_local!" do
    global_cache = described_class.new("mytest_global", namespace: false)
    global_cache["flag"] = true
    global_cache.fetch_local("k", ttl_seconds: 60.0) { "cached" }

    global_cache.clear_local!

    expect(global_cache["flag"]).to eq(nil)
    expect(global_cache.fetch_local("k", ttl_seconds: 60.0) { "rebuilt" }).to eq("rebuilt")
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
