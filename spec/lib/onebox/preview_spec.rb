# frozen_string_literal: true

RSpec.describe Onebox::Preview do
  before do
    stub_request(:get, "https://www.amazon.com/product").to_return(
      status: 200,
      body: onebox_response("amazon"),
    )
  end

  let(:preview_url) { "http://www.amazon.com/product" }
  let(:preview) { described_class.new(preview_url) }

  describe "#to_s" do
    before do
      stub_request(
        :get,
        "https://www.amazon.com/Seven-Languages-Weeks-Programming-Programmers/dp/193435659X",
      ).to_return(status: 200, body: onebox_response("amazon"))
    end

    it "returns some html if given a valid url" do
      title =
        "Seven Languages in Seven Weeks: A Pragmatic Guide to Learning Programming Languages (Pragmatic Programmers)"
      expect(preview.to_s).to include(title)
    end

    it "returns an empty string if the url is not valid" do
      expect(described_class.new("not a url").to_s).to eq("")
    end

    it "returns an empty string if a file is larger than the onebox download limit" do
      url = "https://gitlab.com/discourse/onebox/blob/master/README.md"
      stub_request(:get, "https://gitlab.com/discourse/onebox/raw/master/README.md").to_return(
        status: 200,
        body: "a" * (Onebox.options.max_download_kb.kilobytes + 1),
      )

      expect(described_class.new(url).to_s).to eq("")
    end

    it "returns an empty string for a redirect to a malformed location" do
      stub_request(
        :get,
        "http://www.ncbi.nlm.nih.gov/pubmed/7288891?format=text&report=xml",
      ).to_return(status: 302, headers: { location: "http://[::1" })

      expect(described_class.new("http://www.ncbi.nlm.nih.gov/pubmed/7288891").to_s).to eq("")
    end

    it "returns an empty string for a redirect to an overly long location" do
      stub_request(
        :get,
        "http://www.ncbi.nlm.nih.gov/pubmed/7288891?format=text&report=xml",
      ).to_return(status: 302, headers: { location: "/#{"a" * UrlHelper::MAX_URL_LENGTH}" })

      expect(described_class.new("http://www.ncbi.nlm.nih.gov/pubmed/7288891").to_s).to eq("")
    end

    it "returns an empty string if the response is not modified" do
      stub_request(
        :get,
        "http://www.ncbi.nlm.nih.gov/pubmed/7288891?format=text&report=xml",
      ).to_return(status: 304)

      expect(described_class.new("http://www.ncbi.nlm.nih.gov/pubmed/7288891").to_s).to eq("")
    end

    it "returns an empty string if the response ends early" do
      engine = mock
      engine.stubs(:to_html).raises(EOFError)
      engine.stubs(:placeholder_html).raises(EOFError)
      preview.stubs(:engine).returns(engine)

      expect(preview.to_s).to eq("")
      expect(preview.placeholder_html).to eq("")
    end

    it "returns an empty string on a blocked address or a bad compressed body" do
      [FinalDestination::SSRFError, Zlib::DataError].each do |error|
        engine = mock
        engine.stubs(:to_html).raises(error)
        preview = described_class.new(preview_url)
        preview.stubs(:engine).returns(engine)

        expect(preview.to_s).to eq("")
      end
    end

    it "returns an empty string if the response is too large" do
      engine = mock
      engine.stubs(:to_html).raises(FinalDestination::ResponseTooLarge)
      preview.stubs(:engine).returns(engine)

      expect(preview.to_s).to eq("")
    end
  end

  describe "max_width" do
    let(:iframe_html) do
      '<iframe src="//player.vimeo.com/video/96017582" width="1280" height="720" frameborder="0" title="GO BIG OR GO HOME" webkitallowfullscreen mozallowfullscreen allowfullscreen></iframe>'
    end

    it "doesn't change dimensions without an option" do
      iframe = described_class.new(preview_url)
      iframe.stubs(:engine_html).returns(iframe_html)

      result = iframe.to_s
      expect(result).to include("width=\"1280\"")
      expect(result).to include("height=\"720\"")
    end

    it "doesn't change dimensions if it is smaller than `max_width`" do
      iframe = described_class.new(preview_url, max_width: 2000)
      iframe.stubs(:engine_html).returns(iframe_html)

      result = iframe.to_s
      expect(result).to include("width=\"1280\"")
      expect(result).to include("height=\"720\"")
    end

    it "changes dimensions if larger than `max_width`" do
      iframe = described_class.new(preview_url, max_width: 900)
      iframe.stubs(:engine_html).returns(iframe_html)

      result = iframe.to_s
      expect(result).to include("width=\"900\"")
      expect(result).to include("height=\"506\"")
    end
  end

  describe "engine selection" do
    let(:preview_image_url) { "http://www.example.com/image/without/file_extension" }
    let(:preview_image) { described_class.new(preview_image_url, content_type: "image/png") }

    it "uses the Amazon engine for product links" do
      Onebox::Engine::AmazonOnebox
        .expects(:new)
        .with(preview_url)
        .returns(stub(:options => nil, "options=" => nil, :to_html => "product"))
      expect(preview.to_s).to eq("product")
    end

    it "can match based on content_type" do
      expect(Nokogiri::HTML5.fragment(preview_image.to_s).at_css("img")["src"]).to eq(
        preview_image_url,
      )
    end
  end

  describe "xss" do
    let(:xss) { "wat' onerror='alert(/XSS/)" }
    let(:img_html) { "<img src='#{xss}'>" }

    it "prevents XSS" do
      preview = described_class.new(preview_url)
      preview.stubs(:engine_html).returns(img_html)

      result = preview.to_s
      expect(result).not_to match(/onerror/)
    end
  end

  describe "iframe sanitizer" do
    let(:iframe_html) { "<iframe src='https://thirdparty.example.com'>" }

    it "sanitizes iframes from unknown origins" do
      preview = described_class.new(preview_url)
      preview.stubs(:engine_html).returns(iframe_html)

      result = preview.to_s
      expect(result).not_to include(' src="https://thirdparty.example.com"')
      expect(result).to include(' data-unsanitized-src="https://thirdparty.example.com"')
    end

    it "allows allowed origins" do
      preview =
        described_class.new(preview_url, allowed_iframe_origins: ["https://thirdparty.example.com"])
      preview.stubs(:engine_html).returns(iframe_html)

      result = preview.to_s
      expect(result).to include ' src="https://thirdparty.example.com"'
    end

    it "allows wildcard allowed origins" do
      preview = described_class.new(preview_url, allowed_iframe_origins: ["https://*.example.com"])
      preview.stubs(:engine_html).returns(iframe_html)

      result = preview.to_s
      expect(result).to include ' src="https://thirdparty.example.com"'
    end
  end

  describe "svg sanitization" do
    it "does not allow unexpected elements inside svg" do
      preview = described_class.new(preview_url)
      preview.stubs(:engine_html).returns <<~HTML.strip
        <svg><style>/*Text*/</style></svg>
      HTML

      result = preview.to_s
      expect(result).to eq("<svg></svg>")
    end

    it "does not allow text inside svg" do
      preview = described_class.new(preview_url)
      preview.stubs(:engine_html).returns <<~HTML.strip
        <svg>Hello world</svg>
      HTML

      result = preview.to_s
      expect(result).to eq("<svg></svg>")
    end

    it "allows simple svg" do
      simple_svg =
        '<svg height="210" width="400"><path d="M150 5 L75 200 L225 200 Z" style="fill:none;stroke:green;stroke-width:3"></path></svg>'
      preview = described_class.new(preview_url)
      preview.stubs(:engine_html).returns simple_svg

      result = preview.to_s
      expect(result).to eq(simple_svg)
    end
  end
end
