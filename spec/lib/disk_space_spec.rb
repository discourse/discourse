# frozen_string_literal: true

RSpec.describe DiskSpace do
  describe ".uploads_used_bytes" do
    it "counts the files in the store only" do
      expect { Fabricate(:upload, filesize: 1000) }.to change {
        described_class.uploads_used_bytes
      }.by(1000)

      expect { Fabricate(:upload, url: "", filesize: 5000) }.not_to change {
        described_class.uploads_used_bytes
      }
    end
  end
end
