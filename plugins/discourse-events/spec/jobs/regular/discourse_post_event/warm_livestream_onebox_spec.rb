# frozen_string_literal: true

describe Jobs::WarmLivestreamOnebox do
  let(:livestream_url) { "https://www.youtube.com/live/abc123" }

  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  let(:event) { Fabricate(:event, post: post, livestream: true, location: livestream_url) }

  before { Jobs.run_later! }

  it "publishes a changed post after warming the onebox" do
    event
    Oneboxer.expects(:onebox).with(livestream_url).returns("<aside>cached</aside>")

    messages =
      MessageBus.track_publish("/topic/#{post.topic_id}") do
        described_class.new.execute(event_id: event.id, url: livestream_url)
      end

    expect(messages.first.data).to include(id: post.id, type: :revised)
  end

  it "does not publish when the event URL has changed" do
    stale_url = "https://example.com/old-live"
    event
    Oneboxer.stubs(:onebox).returns("<aside>cached</aside>")

    messages =
      MessageBus.track_publish("/topic/#{post.topic_id}") do
        described_class.new.execute(event_id: event.id, url: stale_url)
      end

    expect(messages).to be_empty
  end

  it "does not publish when the URL is blank" do
    event
    Oneboxer.stubs(:onebox).returns("<aside>cached</aside>")

    messages =
      MessageBus.track_publish("/topic/#{post.topic_id}") do
        described_class.new.execute(event_id: event.id, url: nil)
      end

    expect(messages).to be_empty
  end

  it "does not fetch the onebox again when it is already cached" do
    event
    Discourse.cache.write(
      Oneboxer.onebox_cache_key(livestream_url),
      { onebox: "<aside>cached</aside>" },
    )
    Oneboxer.expects(:onebox).never

    described_class.new.execute(event_id: event.id, url: livestream_url)
  end

  it "does not publish when the event cannot be found" do
    Oneboxer.stubs(:onebox).returns("<aside>cached</aside>")

    messages =
      MessageBus.track_publish("/topic/#{post.topic_id}") do
        described_class.new.execute(event_id: -1, url: livestream_url)
      end

    expect(messages).to be_empty
  end

  it "does not warm a livestream whose host is no longer allowed" do
    event
    SiteSetting.livestream_allowed_hosts = "twitch.tv"
    Oneboxer.expects(:onebox).never

    described_class.new.execute(event_id: event.id, url: livestream_url)
  end

  it "does not warm a scheduled livestream after the event ends" do
    event_date = event.event_dates.first
    freeze_time(event_date.starts_at.end_of_day + 1.minute)
    Oneboxer.expects(:onebox).never

    described_class.new.execute(
      event_id: event.id,
      event_date_id: event_date.id,
      url: livestream_url,
    )
  end
end
