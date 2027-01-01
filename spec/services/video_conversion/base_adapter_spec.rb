# frozen_string_literal: true

RSpec.describe VideoConversion::BaseAdapter do
  before(:each) do
    extensions = SiteSetting.authorized_extensions.split("|")
    SiteSetting.authorized_extensions = (extensions | ["mp4"]).join("|")
  end

  let(:upload) { Fabricate(:video_upload) }
  let(:options) { { quality: "high" } }
  let(:adapter) { described_class.new(upload, options) }

  describe "#initialize" do
    it "sets the upload and options" do
      expect(adapter.instance_variable_get(:@upload)).to eq(upload)
      expect(adapter.instance_variable_get(:@options)).to eq(options)
    end
  end

  describe "#convert" do
    it "raises NotImplementedError" do
      expect { adapter.convert }.to raise_error(
        NotImplementedError,
        "#{described_class} must implement #convert",
      )
    end
  end

  describe "#check_status" do
    it "raises NotImplementedError" do
      expect { adapter.check_status("job-123") }.to raise_error(
        NotImplementedError,
        "#{described_class} must implement #check_status",
      )
    end
  end

  describe "#handle_completion" do
    it "raises NotImplementedError" do
      expect { adapter.handle_completion("job-123", "new-sha1") }.to raise_error(
        NotImplementedError,
        "#{described_class} must implement #handle_completion",
      )
    end
  end
end
