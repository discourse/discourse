# frozen_string_literal: true

describe Jobs::RefreshEventOneboxes do
  let(:livestream_url) { "https://www.youtube.com/live/abc123" }
  let(:policy) { DiscourseEvents::Events::StoredOneboxPolicy.digest }

  fab!(:livestream_event) do
    Fabricate(:event, livestream: true, location: "https://www.youtube.com/live/abc123")
  end
  fab!(:recorded_event) { Fabricate(:event, recording_url: "https://youtu.be/abc") }
  fab!(:plain_event, :event)

  before do
    SiteSetting.discourse_events_enabled = true
    Jobs.run_later!
    livestream_event.update_columns(
      livestream_onebox: "<iframe></iframe>",
      livestream_onebox_url: livestream_url,
      livestream_onebox_policy: policy,
    )
    recorded_event.update_columns(
      recording_onebox: "<iframe></iframe>",
      recording_onebox_url: "https://youtu.be/abc",
      recording_onebox_policy: policy,
    )
  end

  describe "#execute" do
    it "fetches the stored oneboxes again, keeping them in the meantime" do
      described_class.new.execute({})

      expect(livestream_event.reload.livestream_onebox).to eq("<iframe></iframe>")
      expect(recorded_event.reload.recording_onebox).to eq("<iframe></iframe>")
      expect(Jobs::WarmLivestreamOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including(
          "event_id" => livestream_event.id,
          "url" => livestream_url,
          "refresh" => true,
        ),
      )
      expect(Jobs::WarmRecordingOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including(
          "event_id" => recorded_event.id,
          "url" => "https://youtu.be/abc",
          "refresh" => true,
        ),
      )
    end
  end

  it "runs when a setting that shapes oneboxes changes" do
    expect { SiteSetting.allowed_onebox_iframes = "https://player.twitch.tv" }.to change {
      described_class.jobs.size
    }.by(1)

    expect { SiteSetting.title = "Another title" }.not_to change { described_class.jobs.size }
  end
end
