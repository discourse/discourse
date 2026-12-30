# frozen_string_literal: true

describe Jobs::RefreshEventOneboxes do
  let(:livestream_url) { "https://www.youtube.com/live/abc123" }

  fab!(:livestream_event) do
    Fabricate(:event, livestream: true, location: "https://www.youtube.com/live/abc123")
  end
  fab!(:recorded_event) { Fabricate(:event, recording_url: "https://youtu.be/abc") }
  fab!(:plain_event, :event)

  before do
    SiteSetting.discourse_events_enabled = true
    Jobs.run_later!
  end

  describe "#execute" do
    it "fetches the onebox of every event link again" do
      described_class.new.execute({})

      expect(Jobs::WarmLivestreamOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including("event_id" => livestream_event.id, "url" => livestream_url),
      )
      expect(Jobs::WarmRecordingOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including("event_id" => recorded_event.id, "url" => "https://youtu.be/abc"),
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
