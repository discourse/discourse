# frozen_string_literal: true

RSpec.describe WebCrawlerRequest do
  before do
    CachedCounting.reset
    CachedCounting.enable
  end

  after do
    CachedCounting.reset
    CachedCounting.disable
  end

  it "can log crawler requests" do
    freeze_time
    d1 = Time.now.utc.to_date

    4.times { WebCrawlerRequest.increment!("Googlebot") }

    WebCrawlerRequest.increment!("Bingbot")

    freeze_time 1.day.from_now
    d2 = Time.now.utc.to_date

    WebCrawlerRequest.increment!("Googlebot")
    WebCrawlerRequest.increment!("Superbot")

    CachedCounting.flush

    expect(WebCrawlerRequest.find_by(date: d2, user_agent: "Googlebot").count).to eq(1)
    expect(WebCrawlerRequest.find_by(date: d2, user_agent: "Superbot").count).to eq(1)

    expect(WebCrawlerRequest.find_by(date: d1, user_agent: "Googlebot").count).to eq(4)
    expect(WebCrawlerRequest.find_by(date: d1, user_agent: "Bingbot").count).to eq(1)
  end

  it "accumulates counts across multiple flushes" do
    freeze_time
    date = Time.now.utc.to_date

    WebCrawlerRequest.increment!("Googlebot")
    CachedCounting.flush
    CachedCounting.clear_flush_to_db_lock!

    2.times { WebCrawlerRequest.increment!("Googlebot") }
    CachedCounting.flush

    expect(WebCrawlerRequest.find_by(date: date, user_agent: "Googlebot").count).to eq(3)
  end

  it "truncates oversized incompressible user agents to fit the btree index" do
    freeze_time
    date = Time.now.utc.to_date
    rng = Random.new(42)
    alphabet = [*"a".."z", *"A".."Z", *"0".."9"]
    prefix =
      "BadBot/" +
        Array
          .new(WebCrawlerRequest::MAX_USER_AGENT_BYTES - 7) { alphabet[rng.rand(alphabet.length)] }
          .join
    agent1 = prefix + Array.new(2000) { alphabet[rng.rand(alphabet.length)] }.join
    agent2 = prefix + Array.new(2000) { alphabet[rng.rand(alphabet.length)] }.join

    expect(agent1.bytesize).to eq(3000)

    WebCrawlerRequest.increment!(agent1)
    WebCrawlerRequest.increment!(agent2)
    CachedCounting.flush

    record = WebCrawlerRequest.find_by(date: date, user_agent: prefix)
    expect(record).to be_present
    expect(record.count).to eq(2)
    expect(record.user_agent.bytesize).to eq(WebCrawlerRequest::MAX_USER_AGENT_BYTES)
  end

  it "truncates multi-byte UTF-8 user agents by byte size without splitting characters" do
    freeze_time
    date = Time.now.utc.to_date
    # 1024 distinct 4-byte UTF-8 characters (4096 bytes) + 1 leading ASCII byte so
    # byte MAX_USER_AGENT_BYTES lands in the middle of a 4-byte codepoint.
    agent = "a" + (0x1F300..0x1F6FF).map { |cp| cp.chr(Encoding::UTF_8) }.join

    WebCrawlerRequest.increment!(agent)
    CachedCounting.flush

    record = WebCrawlerRequest.find_by(date: date)
    expect(record).to be_present
    expect(record.user_agent).to be_valid_encoding
    expect(record.user_agent.bytesize).to be <= WebCrawlerRequest::MAX_USER_AGENT_BYTES
    expect(record.user_agent.bytesize).to eq(WebCrawlerRequest::MAX_USER_AGENT_BYTES - 3)
    expect(record.count).to eq(1)
  end

  it "handles non UTF-8 user agents, NUL bytes and nil" do
    freeze_time
    date = Time.now.utc.to_date

    WebCrawlerRequest.increment!(("\xFF" * WebCrawlerRequest::MAX_USER_AGENT_BYTES).b)
    WebCrawlerRequest.increment!("BadBot\x00/1.0")
    WebCrawlerRequest.increment!(nil)
    CachedCounting.flush

    expect(WebCrawlerRequest.where(date: date).count).to eq(3)
    expect(WebCrawlerRequest.find_by(date: date, user_agent: "BadBot/1.0").count).to eq(1)
    expect(WebCrawlerRequest.find_by(date: date, user_agent: "").count).to eq(1)
    expect(WebCrawlerRequest.where(date: date).pluck(:user_agent)).to all(
      satisfy { |ua| ua.valid_encoding? && ua.bytesize <= WebCrawlerRequest::MAX_USER_AGENT_BYTES },
    )
  end

  it "defensively truncates pre-existing oversized keys in write_cache!" do
    freeze_time
    date = Time.now.utc.to_date
    rng = Random.new(99)
    alphabet = [*"a".."z", *"A".."Z", *"0".."9"]
    oversized = "LegacyBot/" + Array.new(2990) { alphabet[rng.rand(alphabet.length)] }.join

    WebCrawlerRequest.write_cache!(oversized, 5, date)

    expected = oversized.byteslice(0, WebCrawlerRequest::MAX_USER_AGENT_BYTES)
    record = WebCrawlerRequest.find_by(date: date, user_agent: expected)
    expect(record).to be_present
    expect(record.count).to eq(5)
  end
end
