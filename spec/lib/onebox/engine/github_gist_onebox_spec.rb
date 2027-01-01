# frozen_string_literal: true

RSpec.describe Onebox::Engine::GithubGistOnebox do
  before do
    @link = "https://gist.github.com/karreiro/208fdd59fc4b4c39283b"

    stub_request(:get, "https://api.github.com/gists/208fdd59fc4b4c39283b").to_return(
      status: 200,
      body: onebox_response(described_class.onebox_name),
    )
  end

  include_context "with engines"
  it_behaves_like "an engine"

  describe "the rendered layout" do
    let(:gist_files) { onebox.layout.record.fetch(:gist_files) }

    it "includes contents with 10 lines at most" do
      gist_files.each do |gist_file|
        truncated_lines = gist_file.content.split("\n").size
        expect(truncated_lines).to be < 10
      end
    end
  end

  describe "gist files" do
    def gist_file(content)
      described_class::GistFile.new("filename" => "a.rb", "content" => content)
    end

    it "keeps the first lines of the file" do
      file = gist_file((1..12).map(&:to_s).join("\n") + "\n\n")

      expect(file.content).to eq((1..10).map(&:to_s).join("\n"))
      expect(file).to be_truncated
    end

    it "ignores trailing blank lines when deciding whether to truncate" do
      file = gist_file("1\n" * 10 + "\n\n")

      expect(file.content).to eq(%w[1] * 10 * "\n")
      expect(file).not_to be_truncated
    end

    it "allocates as much for a long file as for a short one" do
      allocations = ->(content) do
        file = gist_file(content)
        allocated_before = GC.stat(:total_allocated_objects)
        file.content
        file.truncated?
        GC.stat(:total_allocated_objects) - allocated_before
      end
      allocations.call("x\n")

      expect(allocations.call("x\n" * 10_000)).to be_within(100).of(allocations.call("x\n" * 1_000))
    end
  end

  describe "#to_html" do
    it "shows the preview type and repository in the header" do
      header = Nokogiri::HTML5.fragment(html).at_css("aside > header")

      expect(header.at_css(".github-onebox__label").text.strip).to eq("Gist")
      expect(header.at_css("a").text.strip).to eq("gist.github.com/karreiro")
      expect(header.at_css("a")["href"]).to eq(link)
    end

    describe "when Gist API responds correctly" do
      it "includes the link to original page" do
        expect(html).to include("https://gist.github.com/karreiro/208fdd59fc4b4c39283b")
      end

      it "includes three files" do
        expect(html).to include("0.rb")
        expect(html).to include("1.js")
        expect(html).to include("2.md")
      end

      it "does not include truncated files" do
        expect(html).not_to include("3.java")
      end

      it "includes gist contents" do
        expect(html).to include("3.times { puts &quot;Gist API test.&quot; }")
        expect(html).to include("console.log(&quot;Hey! ;)&quot;)")
        expect(html).to include("#### Hey, this is a test!")
      end

      it "does not include gist contents from truncated files" do
        expect(html).not_to include("System.out.println(&quot;Wow! This is a test!&quot;);")
      end
    end

    describe "when the rate limit has been reached" do
      before do
        stub_request(:get, "https://api.github.com/gists/208fdd59fc4b4c39283b").to_return(
          status: 403,
        )
      end

      it "includes the link to original page" do
        expect(html).to include("https://gist.github.com/karreiro/208fdd59fc4b4c39283b")
      end

      it "does not include any file" do
        expect(html).not_to include("0.rb")
        expect(html).not_to include("1.js")
        expect(html).not_to include("2.md")
        expect(html).not_to include("3.java")
      end
    end
  end

  describe ".===" do
    it "matches valid Gist URL" do
      valid_url = URI("https://gist.github.com/username/123456")
      expect(described_class === valid_url).to eq(true)
    end

    it "matches valid Gist URL with trailing slash" do
      valid_url_with_slash = URI("https://gist.github.com/username/123456/")
      expect(described_class === valid_url_with_slash).to eq(true)
    end

    it "does not match URL with extra domain" do
      malicious_url = URI("https://gist.github.com.malicious.com/username/123456")
      expect(described_class === malicious_url).to eq(false)
    end

    it "does not match URL with subdomain" do
      subdomain_url = URI("https://sub.gist.github.com/username/123456")
      expect(described_class === subdomain_url).to eq(false)
    end

    it "does not match URL with wrong domain" do
      invalid_url = URI("https://gist.github.io/username/123456")
      expect(described_class === invalid_url).to eq(false)
    end
  end
end
