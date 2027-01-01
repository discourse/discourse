# frozen_string_literal: true

RSpec.describe Onebox::Engine::GitlabBlobOnebox do
  before do
    @link =
      "https://gitlab.com/discourse/onebox/blob/master/lib/onebox/engine/gitlab_blob_onebox.rb"

    stub_request(
      :get,
      "https://gitlab.com/discourse/onebox/raw/master/lib/onebox/engine/gitlab_blob_onebox.rb",
    ).to_return(status: 200, body: onebox_response(described_class.onebox_name))
  end

  include_context "with engines"
  it_behaves_like "an engine"

  describe "#to_html" do
    it "includes file name" do
      expect(html).to include("gitlab_blob_onebox.rb")
    end

    it "includes blob contents" do
      expect(html).to include("module Onebox")
    end

    it "allocates as much for a long file as for a short one" do
      short_file = allocations_rendering("x\n" * 1_000)
      long_file = allocations_rendering("x\n" * 10_000)

      expect(long_file).to be_within(100).of(short_file)
    end

    def allocations_rendering(contents)
      stub_request(
        :get,
        "https://gitlab.com/discourse/onebox/raw/master/lib/onebox/engine/gitlab_blob_onebox.rb",
      ).to_return(status: 200, body: contents)

      3
        .times
        .map do
          onebox = described_class.new(@link)
          allocated_before = GC.stat(:total_allocated_objects)
          onebox.to_html
          GC.stat(:total_allocated_objects) - allocated_before
        end
        .min
    end
  end

  describe ".===" do
    it "matches valid GitLab blob URL" do
      valid_url = URI("https://gitlab.com/group/project/-/blob/main/file.txt")
      expect(described_class === valid_url).to eq(true)
    end

    it "matches valid GitLab blob URL with www" do
      valid_url_with_www = URI("https://www.gitlab.com/group/project/-/blob/main/file.txt")
      expect(described_class === valid_url_with_www).to eq(true)
    end

    it "does not match URL with extra domain" do
      malicious_url = URI("https://gitlab.com.malicious.com/group/project/-/blob/main/file.txt")
      expect(described_class === malicious_url).to eq(false)
    end

    it "does not match URL with subdomain" do
      subdomain_url = URI("https://sub.gitlab.com/group/project/-/blob/main/file.txt")
      expect(described_class === subdomain_url).to eq(false)
    end

    it "does not match URL with invalid path" do
      invalid_path_url = URI("https://gitlab.com/group/project/-/tree/main")
      expect(described_class === invalid_path_url).to eq(false)
    end
  end
end
