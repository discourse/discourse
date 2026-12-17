# frozen_string_literal: true

describe Jobs::WarmRecordingOnebox do
  subject(:job) { described_class.new }

  let(:onebox) { "<aside>Recording</aside>" }
  let(:policy) { DiscourseEvents::Events::StoredOneboxPolicy.digest }

  fab!(:post)
  fab!(:event) { Fabricate(:event, post: post, recording_url: "youtu.be/abc") }

  describe "#execute" do
    it "stores the onebox with its URL and policy and tells clients to refresh the event" do
      Oneboxer.stubs(:onebox).with("https://youtu.be/abc", anything).returns(onebox)

      messages =
        MessageBus.track_publish("/discourse-post-event/#{post.topic_id}") do
          job.execute(event_id: event.id, url: "https://youtu.be/abc")
        end

      expect(event.reload).to have_attributes(
        recording_onebox: onebox,
        recording_onebox_url: "https://youtu.be/abc",
        recording_onebox_policy: policy,
      )
      expect(messages.map(&:data)).to contain_exactly({ id: event.id })
    end

    it "stores nothing for a recording the event no longer has" do
      event.update_columns(recording_url: "https://youtu.be/def")
      Oneboxer.stubs(:onebox).returns(onebox)

      job.execute(event_id: event.id, url: "https://youtu.be/abc")

      expect(event.reload.recording_onebox).to be_nil
    end

    it "stores nothing for a recording that links to this site" do
      url = "#{Discourse.base_url}/t/#{post.topic.slug}/#{post.topic_id}"
      event.update_columns(recording_url: url)

      job.execute(event_id: event.id, url: url)

      expect(event.reload.recording_onebox).to be_nil
    end

    it "stores a recording whose link fills the URL column once a scheme is added" do
      long_url = "youtu.be/#{"a" * 990}"
      event.update_columns(recording_url: long_url)
      Oneboxer.stubs(:onebox).returns(onebox)

      job.execute(event_id: event.id, url: "https://#{long_url}")

      expect(event.reload.recording_onebox).to eq(onebox)
    end
  end
end
