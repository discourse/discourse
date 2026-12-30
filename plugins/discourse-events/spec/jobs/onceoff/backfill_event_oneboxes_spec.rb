# frozen_string_literal: true

describe Jobs::BackfillEventOneboxes do
  let(:livestream_url) { "https://www.youtube.com/live/abc123" }

  fab!(:livestream_event) do
    Fabricate(:event, livestream: true, location: "https://www.youtube.com/live/abc123")
  end
  fab!(:recorded_event) { Fabricate(:event, recording_url: "https://youtu.be/abc") }
  fab!(:plain_event, :event)
  fab!(:deleted_event) do
    Fabricate(:event, recording_url: "https://youtu.be/deleted", deleted_at: 1.day.ago)
  end

  before { Jobs.run_later! }

  describe "#execute_onceoff" do
    it "warms the oneboxes of existing livestreams and recordings only" do
      described_class.new.execute_onceoff({})

      expect(Jobs::WarmLivestreamOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including("event_id" => livestream_event.id, "url" => livestream_url),
      )
      expect(Jobs::WarmRecordingOnebox.jobs.map { |job| job["args"].first }).to contain_exactly(
        a_hash_including("event_id" => recorded_event.id, "url" => "https://youtu.be/abc"),
      )
    end
  end
end
