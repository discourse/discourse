# frozen_string_literal: true

RSpec.describe Onebox::Engine::AllowlistedGenericOnebox do
  describe ".===" do
    it "matches any domain" do
      expect(described_class === URI("http://foo.bar/resource")).to be(true)
    end

    it "doesn't match an IP address" do
      expect(described_class === URI("http://1.2.3.4/resource")).to be(false)
      expect(described_class === URI("http://1.2.3.4:1234/resource")).to be(false)
    end
  end

  describe "html_providers" do
    class HTMLOnebox < Onebox::Engine::AllowlistedGenericOnebox
      def data
        { html: "cool html", height: 123, provider_name: "CoolSite" }
      end
    end

    it "doesn't return the HTML when the provider does not match the URL host" do
      Onebox::Engine::AllowlistedGenericOnebox.html_providers = {}
      expect(HTMLOnebox.new("http://coolsite.com").to_html).to be_nil
    end

    it "returns the HTML when the provider matches the URL host" do
      Onebox::Engine::AllowlistedGenericOnebox.html_providers = { "CoolSite" => ["coolsite.com"] }
      expect(HTMLOnebox.new("http://coolsite.com").to_html).to eq "cool html"
    end
  end

  describe "rewrites" do
    class DummyOnebox < Onebox::Engine::AllowlistedGenericOnebox
      def generic_html
        "<iframe src='http://youtube.com/asdf'></iframe>"
      end
    end

    it "doesn't rewrite URLs that arent in the list" do
      Onebox::Engine::AllowlistedGenericOnebox.rewrites = []
      expect(
        DummyOnebox.new("http://youtube.com").to_html,
      ).to eq "<iframe src='http://youtube.com/asdf'></iframe>"
    end

    it "rewrites URLs when allowlisted" do
      Onebox::Engine::AllowlistedGenericOnebox.rewrites = %w[youtube.com]
      expect(
        DummyOnebox.new("http://youtube.com").to_html,
      ).to eq "<iframe src='https://youtube.com/asdf'></iframe>"
    end
  end

  describe "oembed_providers" do
    let(:url) { "http://www.meetup.com/Toronto-Ember-JS-Meetup/events/219939537" }

    before do
      stub_request(:get, url).to_return(status: 200, body: onebox_response("meetup"))
      stub_request(:get, "http://api.meetup.com/oembed?url=#{url}").to_return(
        status: 200,
        body: onebox_response("meetup_oembed"),
      )
    end

    it "uses the endpoint for the url" do
      onebox = described_class.new("http://www.meetup.com/Toronto-Ember-JS-Meetup/events/219939537")
      expect(onebox.raw).not_to be_nil
      expect(onebox.raw[:title]).to eq "February EmberTO Meet-up"
    end
  end

  describe "cookie support" do
    let(:url) do
      "http://www.dailymail.co.uk/news/article-479146/Brutality-justice-The-truth-tarred-feathered-drug-dealer.html"
    end

    it "sends the cookie with the request" do
      stub_request(:get, url).with(headers: { cookie: "evil=trout" }).to_return(
        status: 200,
        body: onebox_response("dailymail"),
      )

      onebox = described_class.new(url)
      onebox.options = { cookie: "evil=trout" }

      expect(onebox.to_html).not_to be_empty
    end

    it "fetches site_name and article_published_time tags" do
      stub_request(:get, url).to_return(status: 200, body: onebox_response("dailymail"))
      onebox = described_class.new(url)

      expect(onebox.to_html).to include("Mail Online &ndash; 8 Aug 14")
    end
  end

  describe "canonical link" do
    context "when using canonical link if available" do
      let(:mobile_url) do
        "https://m.etsy.com/in-en/listing/87673424/personalized-word-pillow-case-letter"
      end
      let(:canonical_url) do
        "https://www.etsy.com/in-en/listing/87673424/personalized-word-pillow-case-letter"
      end

      before do
        stub_request(:get, mobile_url).to_return(status: 200, body: onebox_response("etsy_mobile"))
        stub_request(:get, canonical_url).to_return(status: 200, body: onebox_response("etsy"))
        stub_request(:head, canonical_url).to_return(status: 200, body: "")
      end

      it "fetches opengraph data and price from canonical link" do
        onebox = described_class.new(mobile_url)
        expect(onebox.to_html).not_to be_nil
        expect(onebox.to_html).to include("images/favicon.ico")
        expect(onebox.to_html).to include("Etsy")
        expect(onebox.to_html).to include("Personalized Word Pillow Case")
        expect(onebox.to_html).to include(
          "Allow your personality to shine through your decor; this contemporary and modern accent will help you do just that.",
        )
        expect(onebox.to_html).to include(
          "https://i.etsystatic.com/6088772/r/il/719b4b/1631899982/il_570xN.1631899982_2iay.jpg",
        )
        expect(onebox.to_html).to include("CAD 52.00")
      end
    end

    context "when not using canonical link for Discourse topics" do
      let(:discourse_topic_url) do
        "https://meta.discourse.org/t/congratulations-most-stars-in-2013-github-octoverse/12483"
      end
      let(:discourse_topic_reply_url) do
        "https://meta.discourse.org/t/congratulations-most-stars-in-2013-github-octoverse/12483/2"
      end

      before do
        stub_request(:get, discourse_topic_url).to_return(
          status: 200,
          body: onebox_response("discourse_topic"),
        )
        stub_request(:get, discourse_topic_reply_url).to_return(
          status: 200,
          body: onebox_response("discourse_topic_reply"),
        )
      end

      it "fetches opengraph data from original link" do
        onebox = described_class.new(discourse_topic_reply_url)
        expect(onebox.to_html).not_to be_nil
        expect(onebox.to_html).to include("Congratulations, most stars in 2013 GitHub Octoverse!")
        expect(onebox.to_html).to include(
          "Thanks for that link and thank you – and everyone else who is contributing to the project!",
        )
        expect(onebox.to_html).to include(
          "https://d11a6trkgmumsb.cloudfront.net/optimized/2X/d/d063b3b0807377d98695ee08042a9ba0a8c593bd_2_690x362.png",
        )
      end
    end
  end

  describe "to_html" do
    let(:original_link) do
      "http://www.dailymail.co.uk/pages/live/articles/news/news.html?in_article_id=479146&in_page_id=1770"
    end
    let(:redirect_link) do
      "http://www.dailymail.co.uk/news/article-479146/Brutality-justice-The-truth-tarred-feathered-drug-dealer.html"
    end

    before do
      stub_request(:get, original_link).to_return(status: 301, headers: { location: redirect_link })
      stub_request(:get, redirect_link).to_return(status: 200, body: onebox_response("dailymail"))
      stub_request(:head, redirect_link).to_return(status: 200, body: "")
    end

    around do |example|
      previous_options = Onebox.options.to_h
      example.run
      Onebox.options = previous_options
    end

    it "follows redirects and includes the summary" do
      Onebox.options = { redirect_limit: 2 }
      onebox = described_class.new(original_link)
      expect(onebox.to_html).to include("It was the most chilling image of the week")
    end

    it "recives an error with too many redirects" do
      Onebox.options = { redirect_limit: 1 }
      onebox = described_class.new(original_link)
      expect(onebox.to_html).to be_nil
    end
  end

  describe "media oneboxes" do
    it "escapes metadata in video and player attributes" do
      payload = "x'\"><div class='injected'></div>"
      stub_request(:get, "https://example.com/video").to_return(body: <<~HTML)
        <meta property="og:type" content="video.other">
        <meta property="og:video" content="https://example.com/video.mp4">
        <meta property="og:video:type" content="video/mp4">
        <meta name="twitter:title" content="#{CGI.escapeHTML(payload)}">
      HTML
      stub_request(:get, "https://example.com/player").to_return(body: <<~HTML)
        <meta name="twitter:card" content="player">
        <meta name="twitter:player" content="https://example.com/embed">
        <meta name="twitter:player:width" content="#{CGI.escapeHTML(payload)}">
      HTML

      player_onebox = described_class.new("https://example.com/player")
      player_onebox.options = { allowed_iframe_regexes: [%r{\Ahttps://example\.com/}] }

      video = Nokogiri::HTML5.fragment(described_class.new("https://example.com/video").to_html)
      player = Nokogiri::HTML5.fragment(player_onebox.to_html)

      expect(video.at_css("video")["title"]).to eq(payload)
      expect(player.at_css("iframe")["width"]).to eq(payload)
    end
  end

  describe "missing description" do
    let(:url) { "https://en-americas-support.nintendo.com/app/answers/detail/a_id/67660" }

    before do
      stub_request(:get, url).to_return(status: 200, body: onebox_response("title_no_description"))
      stub_request(
        :get,
        "https://en-americas-support.nintendo.com/app/answers/detail/a_id/67660/~/discontinuation-of-earning-my-nintendo-gold-points",
      ).to_return(status: 200, body: onebox_response("title_no_description"))
      stub_request(
        :head,
        "https://en-americas-support.nintendo.com/app/answers/detail/a_id/67660/~/discontinuation-of-earning-my-nintendo-gold-points",
      ).to_return(status: 200, body: "")
    end

    it "shows a title-only onebox" do
      onebox = described_class.new(url)
      expect(onebox.to_html).not_to be_nil
    end

    it "does not consider this an error" do
      onebox = described_class.new(url)
      onebox.data
      expect(onebox.errors.key?(:description)).to be(false)
    end

    context "when working without description if image is present" do
      before do
        stub_request(
          :get,
          "https://edition.cnn.com/2020/05/15/health/gallery/coronavirus-people-adopting-pets-photos/index.html",
        ).to_return(status: 200, body: onebox_response("cnn"))
        stub_request(
          :get,
          "https://www.cnn.com/2020/05/15/health/gallery/coronavirus-people-adopting-pets-photos/index.html",
        ).to_return(status: 200, body: onebox_response("cnn"))
        stub_request(
          :head,
          "https://www.cnn.com/2020/05/15/health/gallery/coronavirus-people-adopting-pets-photos/index.html",
        ).to_return(status: 200, body: "")
      end

      it "shows basic onebox" do
        onebox =
          described_class.new(
            "https://edition.cnn.com/2020/05/15/health/gallery/coronavirus-people-adopting-pets-photos/index.html",
          )
        expect(onebox.to_html).not_to be_nil
        expect(onebox.to_html).to include(
          "https://edition.cnn.com/2020/05/15/health/gallery/coronavirus-people-adopting-pets-photos/index.html",
        )
        expect(onebox.to_html).to include(
          "https://cdn.cnn.com/cnnnext/dam/assets/200427093451-10-coronavirus-people-adopting-pets-super-tease.jpg",
        )
        expect(onebox.to_html).to include(
          "People are fostering and adopting pets during the pandemic",
        )
      end
    end

    context "when using basic meta description when necessary" do
      before do
        stub_request(:get, "https://www.example.com/og-content").to_return(
          status: 200,
          body:
            '<html><head><meta property="og:title" content="OG Title"/><meta property="og:description" content="OG description for testing"/></head><body></body></html>',
        )
        stub_request(:get, "https://www.example.com/content").to_return(
          status: 200,
          body: onebox_response("basic_description"),
        )
      end

      it "uses opengraph tags when present" do
        onebox = described_class.new("https://www.example.com/og-content")
        expect(onebox.to_html).to include("OG description for testing")
      end

      it "fallback to basic meta description if other description tags are missing" do
        onebox = described_class.new("https://www.example.com/content")
        expect(onebox.to_html).to include("basic meta description")
      end
    end
  end

  describe "article html hosts" do
    context "when returning an article_html with a thumbnail" do
      before do
        stub_request(
          :get,
          "https://www.assemblyai.com/blog/how-rlhf-preference-model-tuning-works-and-how-things-may-go-wrong/",
        ).to_return(status: 200, body: onebox_response("assemblyai"))
      end

      it "shows article thumbnail with correct size" do
        onebox =
          described_class.new(
            "https://www.assemblyai.com/blog/how-rlhf-preference-model-tuning-works-and-how-things-may-go-wrong/",
          )

        expect(onebox.to_html).to include("width=\"1600\"")
        expect(onebox.to_html).to include("height=\"900\"")
      end
    end

    context "when returning article_html for hosts in article_html_hosts" do
      before do
        stub_request(:get, "https://www.imdb.com/title/tt0108002/").to_return(
          status: 200,
          body: onebox_response("imdb"),
        )
      end

      it "shows article onebox" do
        onebox = described_class.new("https://www.imdb.com/title/tt0108002/")
        expect(onebox.to_html).to include("https://www.imdb.com/title/tt0108002")
        expect(onebox.to_html).to include(
          "https://m.media-amazon.com/images/M/MV5BZGUzMDU1YmQtMzBkOS00MTNmLTg5ZDQtZjY5Njk4Njk2MmRlXkEyXkFqcGdeQXVyNjc1NTYyMjg@._V1_FMjpg_UX1000_.jpg",
        )
        expect(onebox.to_html).to include("Rudy (1993) - IMDb")
        expect(onebox.to_html).to include(
          "Rudy: Directed by David Anspaugh. With Sean Astin, Jon Favreau, Ned Beatty, Greta Lind. Rudy has always been told that he was too small to play college football.",
        )
      end

      it "shows rating" do
        onebox = described_class.new("https://www.imdb.com/title/tt0108002/")
        expect(onebox.to_html).to include("7.5")
      end

      it "shows duration" do
        onebox = described_class.new("https://www.imdb.com/title/tt0108002/")
        expect(onebox.to_html).to include("01:54")
      end
    end
  end

  describe "#to_html" do
    it "ignores page metadata for layout_class and link" do
      url = "https://example.com/article"
      stub_request(:get, url).to_return(body: <<~HTML)
        <html><head>
          <meta property="og:title" content="Article Title">
          <meta property="og:link" content="https://spoofed.example.com/other">
          <meta name="twitter:layout_class" content="injected-class">
        </head></html>
      HTML

      aside = Nokogiri::HTML5.fragment(described_class.new(url).to_html).at_css("aside")

      expect(aside["class"]).to eq("onebox allowlistedgeneric")
      expect(aside["data-onebox-src"]).to eq(url)
      expect(aside.css("a").map { |anchor| anchor["href"] }.uniq).to eq([url])
    end

    context "with an allowed iframe from an untrusted oEmbed provider" do
      let(:url) { "https://example.com/video" }
      let(:iframe_source) { "https://www.youtube.com/embed/dQw4w9WgXcQ" }
      let(:onebox) do
        described_class
          .new(url)
          .tap { |onebox| onebox.options = { allowed_iframe_regexes: [/\A#{iframe_source}\z/] } }
      end

      before { stub_request(:get, url).to_return(body: <<~HTML) }
          <link type="application/json+oembed" href="https://example.com/oembed">
        HTML

      it "drops markup nested inside the iframe" do
        stub_request(:get, "https://example.com/oembed").to_return(body: { html: <<~HTML }.to_json)
          <svg><iframe src="#{iframe_source}"><style><![CDATA[</iframe><style>body { display: none; }</style>]]></style></iframe></svg>
        HTML

        elements = Nokogiri::HTML5.fragment(onebox.to_html).css("*")

        expect(elements.map(&:name)).to eq(["iframe"])
      end

      it "takes only the iframe's source, height, title and fullscreen option" do
        stub_request(:get, "https://example.com/oembed").to_return(body: { html: <<~HTML }.to_json)
          <iframe src="#{iframe_source}" height="204" title="A video" allowfullscreen class="dialog-container" id="reply-control" style="position: fixed" data-original-href="https://example.com/other" hidden></iframe>
        HTML

        iframe = Nokogiri::HTML5.fragment(onebox.to_html).at_css("iframe")

        expect(iframe.to_h).to eq(
          "src" => iframe_source,
          "height" => "204",
          "title" => "A video",
          "allowfullscreen" => "",
          "width" => "100%",
          "scrolling" => "no",
          "frameborder" => "0",
        )
      end
    end
  end
end
