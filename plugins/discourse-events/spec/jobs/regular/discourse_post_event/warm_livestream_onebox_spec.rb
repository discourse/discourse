# frozen_string_literal: true

describe Jobs::WarmLivestreamOnebox do
  subject(:job) { described_class.new }

  let(:livestream_url) { "https://www.youtube.com/live/abc123" }
  let(:onebox) { "<aside>Livestream player</aside>" }
  let(:policy) { DiscourseEvents::Events::StoredOneboxPolicy.digest }
  let(:channel) { "/discourse-post-event/#{post.topic_id}" }

  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }
  fab!(:event) do
    Fabricate(:event, post: post, livestream: true, location: "https://www.youtube.com/live/abc123")
  end

  before { Jobs.run_later! }

  describe "#execute" do
    it "stores the onebox with its URL and policy and tells clients to refresh the event" do
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns(onebox)

      messages = MessageBus.track_publish { job.execute(event_id: event.id, url: livestream_url) }

      expect(event.reload).to have_attributes(
        livestream_onebox: onebox,
        livestream_onebox_url: livestream_url,
        livestream_onebox_policy: policy,
      )
      expect(messages.find { |message| message.channel == channel }.data).to eq({ id: event.id })
      expect(
        messages.find { |message| message.channel == "/topic/#{post.topic_id}" }.data,
      ).to include(id: post.id, type: :revised)
    end

    it "only refreshes the event, not the post, when a stored onebox changes" do
      event.update_columns(
        livestream_onebox: "<aside>Old</aside>",
        livestream_onebox_url: livestream_url,
        livestream_onebox_policy: policy,
      )
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns(onebox)

      messages = MessageBus.track_publish { job.execute(event_id: event.id, url: livestream_url) }

      expect(event.reload.livestream_onebox).to eq(onebox)
      expect(messages.map(&:channel)).to contain_exactly(channel)
    end

    it "fetches past the onebox cache when asked to refresh" do
      Discourse.cache.write(
        Oneboxer.onebox_cache_key(livestream_url),
        { onebox: "<aside>Old</aside>" },
      )
      Oneboxer.stubs(:compute_external_onebox).returns({ onebox: onebox })

      job.execute(event_id: event.id, url: livestream_url, refresh: true)

      expect(event.reload.livestream_onebox).to eq(onebox)
    end

    it "stores the same onebox again, with the current policy, once a setting has changed" do
      event.update_columns(
        livestream_onebox: onebox,
        livestream_onebox_url: livestream_url,
        livestream_onebox_policy: policy,
      )
      SiteSetting.blocked_onebox_domains = "example.com"
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns(onebox)

      job.execute(event_id: event.id, url: livestream_url)

      expect(event.reload.livestream_onebox_policy).to eq(
        DiscourseEvents::Events::StoredOneboxPolicy.digest,
      )
    end

    it "does not publish when the stored onebox is unchanged" do
      event.update_columns(
        livestream_onebox: onebox,
        livestream_onebox_url: livestream_url,
        livestream_onebox_policy: policy,
      )
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns(onebox)

      messages =
        MessageBus.track_publish(channel) { job.execute(event_id: event.id, url: livestream_url) }

      expect(messages).to be_empty
    end

    it "keeps the stored onebox and retries later when the fetch comes back blank" do
      event.update_columns(
        livestream_onebox: onebox,
        livestream_onebox_url: livestream_url,
        livestream_onebox_policy: policy,
      )
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns("")
      freeze_time

      messages =
        MessageBus.track_publish(channel) do
          expect_enqueued_with(
            job: :warm_livestream_onebox,
            args: {
              event_id: event.id,
              url: livestream_url,
              attempt: 1,
            },
            at: described_class::RETRY_DELAYS.first.from_now,
          ) { job.execute(event_id: event.id, url: livestream_url) }
        end

      expect(event.reload.livestream_onebox).to eq(onebox)
      expect(messages).to be_empty
    end

    it "stops retrying after the last attempt" do
      Oneboxer.stubs(:onebox).with(livestream_url, anything).returns("")

      expect_not_enqueued_with(job: :warm_livestream_onebox) do
        job.execute(
          event_id: event.id,
          url: livestream_url,
          attempt: described_class::RETRY_DELAYS.size,
        )
      end
    end

    it "stores nothing for a URL the event no longer has" do
      stale_url = "https://www.youtube.com/live/old"
      Oneboxer.stubs(:onebox).returns(onebox)

      job.execute(event_id: event.id, url: stale_url)

      expect(event.reload).to have_attributes(livestream_onebox: nil, livestream_onebox_url: nil)
    end

    it "stores nothing when the URL changes while the onebox is being fetched" do
      new_url = "https://www.youtube.com/live/def456"
      Oneboxer
        .stubs(:onebox)
        .with do |url, _options|
          DiscourseEvents::Events::Event.where(id: event.id).update_all(location: new_url)
          url == livestream_url
        end
        .returns(onebox)

      job.execute(event_id: event.id, url: livestream_url)

      expect(event.reload).to have_attributes(livestream_onebox: nil, livestream_onebox_url: nil)
    end

    it "stores nothing for a livestream whose host is no longer allowed" do
      SiteSetting.livestream_allowed_hosts = "twitch.tv"
      Oneboxer.stubs(:onebox).returns(onebox)

      job.execute(event_id: event.id, url: livestream_url)

      expect(event.reload.livestream_onebox).to be_nil
    end

    it "does nothing when the event cannot be found" do
      Oneboxer.stubs(:onebox).returns(onebox)

      expect { job.execute(event_id: -1, url: livestream_url) }.not_to raise_error
    end
  end
end
