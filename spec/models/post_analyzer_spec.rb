# frozen_string_literal: true

RSpec.describe PostAnalyzer do
  let(:default_topic_id) { 12 }
  let(:url) { "https://twitter.com/evil_trout/status/345954894420787200" }

  describe "#cook" do
    let(:post_analyzer) { PostAnalyzer.new nil, nil }

    let(:raw) { "Here's a tweet:\n#{url}" }
    let(:options) { {} }

    before { Oneboxer.stubs(:onebox) }

    it "fetches the cached onebox for any urls in the post" do
      Oneboxer.expects(:cached_onebox).with(url).returns("something")
      post_analyzer.cook(raw, options)
      expect(post_analyzer.found_oneboxes?).to be(true)
    end

    it "does not invalidate the onebox cache" do
      Oneboxer.expects(:invalidate).with(url).never
      post_analyzer.cook(raw, options)
    end

    context "when invalidating oneboxes" do
      let(:options) { { invalidate_oneboxes: true } }

      it "invalidates the oneboxes for urls in the post" do
        Oneboxer.expects(:invalidate).with url
        InlineOneboxer.expects(:invalidate).with url
        post_analyzer.cook(raw, options)
      end
    end

    it "does nothing when the cook_method is 'raw_html'" do
      cooked = post_analyzer.cook("Hello <div/> world", cook_method: Post.cook_methods[:raw_html])
      expect(cooked).to eq("Hello <div/> world")
    end

    it "does not interpret Markdown when cook_method is 'email' and raw contains plaintext" do
      cooked =
        post_analyzer.cook(
          "[plaintext]\n*this is not italic* and here is a link: https://www.example.com\n[/plaintext]",
          cook_method: Post.cook_methods[:email],
        )
      expect(cooked).to eq(
        '*this is not italic* and here is a link: <a href="https://www.example.com">https://www.example.com</a>',
      )
    end

    it "does interpret Markdown when cook_method is 'email' and raw does not contain plaintext" do
      cooked = post_analyzer.cook("*this is italic*", cook_method: Post.cook_methods[:email])
      expect(cooked).to eq("<p><em>this is italic</em></p>")
    end

    it "does interpret Markdown when cook_method is 'regular'" do
      cooked = post_analyzer.cook("*this is italic*", cook_method: Post.cook_methods[:regular])
      expect(cooked).to eq("<p><em>this is italic</em></p>")
    end

    it "does interpret Markdown when not cook_method is set" do
      cooked = post_analyzer.cook("*this is italic*")
      expect(cooked).to eq("<p><em>this is italic</em></p>")
    end

    it "respects SiteSetting.max_oneboxes_per_post" do
      SiteSetting.max_oneboxes_per_post = 2
      Oneboxer.stubs(:cached_onebox).with(url).returns("something")

      cooked = post_analyzer.cook(<<~RAW)
        #{url}

        #{url}

        #{url}
      RAW

      expect(cooked).to match_html(<<~HTML)
        <p>something</p>
        <p>something</p>
        <p><a href="#{url}" rel="noopener nofollow ugc">#{url}</a></p>
      HTML
    end

    it "only renders max_oneboxes_per_post oneboxes for repeats of a cached URL" do
      SiteSetting.max_oneboxes_per_post = 2
      Oneboxer.stubs(:cached_onebox).with(url).returns("<div>something</div>")

      raw = Array.new(3, "<a class=\"onebox\" href=\"#{url}\">#{url}</a>").join("\n\n")

      cooked = post_analyzer.cook(raw)

      expect(cooked).to have_tag("div", text: "something", count: 2)
      expect(cooked).to have_tag("a", with: { href: url }, count: 1)
    end
  end

  describe "links" do
    let(:raw_no_links) { "hello world my name is evil trout" }
    let(:raw_one_link_md) { "[jlawr](http://www.imdb.com/name/nm2225369)" }
    let(:raw_two_links_html) do
      "<a href='http://disneyland.disney.go.com/'>disney</a> <a href='http://reddit.com'>reddit</a>"
    end
    let(:raw_three_links) do
      "http://discourse.org and http://discourse.org/another_url and http://www.imdb.com/name/nm2225369"
    end
    let(:raw_elided) do
      "<details class='elided'>\n<summary title='Show trimmed content'>&#183;&#183;&#183;</summary>\nhttp://discourse.org\n</details>"
    end

    describe "raw_links" do
      it "returns a blank collection for a post with no links" do
        post_analyzer = PostAnalyzer.new(raw_no_links, default_topic_id)
        expect(post_analyzer.raw_links).to be_blank
      end

      it "finds a link within markdown" do
        post_analyzer = PostAnalyzer.new(raw_one_link_md, default_topic_id)
        expect(post_analyzer.raw_links).to eq(["http://www.imdb.com/name/nm2225369"])
      end

      it "can find two links from html" do
        post_analyzer = PostAnalyzer.new(raw_two_links_html, default_topic_id)
        expect(post_analyzer.raw_links).to eq(
          %w[http://disneyland.disney.go.com/ http://reddit.com],
        )
      end

      it "can find three links without markup" do
        post_analyzer = PostAnalyzer.new(raw_three_links, default_topic_id)
        expect(post_analyzer.raw_links).to eq(
          %w[
            http://discourse.org
            http://discourse.org/another_url
            http://www.imdb.com/name/nm2225369
          ],
        )
      end

      it "doesn't extract links from elided part" do
        post_analyzer = PostAnalyzer.new(raw_elided, default_topic_id)
        post_analyzer.expects(:cooked_without_oneboxes).returns(
          "<p><details class='elided'>\n<summary title='Show trimmed content'>&#183;&#183;&#183;</summary>\n<a href='http://discourse.org'>discourse.org</a>\n</details></p>",
        )
        expect(post_analyzer.raw_links).to be_blank
      end
    end

    describe "linked_hosts" do
      it "returns blank with no links" do
        post_analyzer = PostAnalyzer.new(raw_no_links, default_topic_id)
        expect(post_analyzer.linked_hosts).to be_blank
      end

      it "returns the host and a count for links" do
        post_analyzer = PostAnalyzer.new(raw_two_links_html, default_topic_id)
        expect(post_analyzer.linked_hosts).to eq("disneyland.disney.go.com" => 1, "reddit.com" => 1)
      end

      it "counts each host once when multiple links share a host" do
        post_analyzer = PostAnalyzer.new(raw_three_links, default_topic_id)
        expect(post_analyzer.linked_hosts).to eq("discourse.org" => 1, "www.imdb.com" => 1)
      end
    end
  end

  describe "embedded_media_count" do
    let(:raw_post_one_image_md) { "![sherlock](http://bbc.co.uk/sherlock.jpg)" }
    let(:raw_post_two_images_html) do
      "<img src='http://discourse.org/logo.png'> <img src='http://bbc.co.uk/sherlock.jpg'>"
    end
    let(:raw_post_with_avatars) do
      '<img alt="smiley" title=":smiley:" src="/assets/emoji/smiley.png" class="avatar"> <img alt="wink" title=":wink:" src="/assets/emoji/wink.png" class="avatar">'
    end
    let(:raw_post_with_favicon) { '<img src="/images/favicons/discourse.png" class="favicon">' }
    let(:raw_post_with_thumbnail) { '<img src="/assets/emoji/smiley.png" class="thumbnail">' }
    let(:raw_post_with_two_classy_images) do
      "<img src='http://discourse.org/logo.png' class='classy'> <img src='http://bbc.co.uk/sherlock.jpg' class='classy'>"
    end
    let(:raw_post_with_two_embedded_media) do
      '<video width="950" height="700" controls><source src="https://bbc.co.uk/news.mp4" type="video/mp4"></video><audio controls><source type="audio/mpeg" src="https://example.com/audio.mp3"></audio>'
    end

    it "returns 0 images for an empty post" do
      post_analyzer = PostAnalyzer.new("Hello world", nil)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "finds images from markdown" do
      post_analyzer = PostAnalyzer.new(raw_post_one_image_md, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(1)
    end

    it "finds images from HTML" do
      post_analyzer = PostAnalyzer.new(raw_post_two_images_html, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(2)
    end

    it "finds video and audio from HTML" do
      post_analyzer = PostAnalyzer.new(raw_post_with_two_embedded_media, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(2)
    end

    it "doesn't count avatars as images" do
      post_analyzer = PostAnalyzer.new(raw_post_with_avatars, default_topic_id)
      PrettyText.stubs(:cook).returns(raw_post_with_avatars)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "doesn't count favicons as images" do
      post_analyzer = PostAnalyzer.new(raw_post_with_favicon, default_topic_id)
      PrettyText.stubs(:cook).returns(raw_post_with_favicon)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "doesn't count thumbnails as images" do
      post_analyzer = PostAnalyzer.new(raw_post_with_thumbnail, default_topic_id)
      PrettyText.stubs(:cook).returns(raw_post_with_thumbnail)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "doesn't count allowlisted images" do
      Post.stubs(:allowed_image_classes).returns(["classy"])
      PrettyText.stubs(:cook).returns(raw_post_with_two_classy_images)
      post_analyzer = PostAnalyzer.new(raw_post_with_two_classy_images, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "ignores onebox links without a URL" do
      post_analyzer = PostAnalyzer.new("<a class='onebox'>click</a>", default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "counts video uploads" do
      post_analyzer = PostAnalyzer.new("![clip|video](upload://abc.mp4)", default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(1)
    end

    it "counts cached image oneboxes" do
      url = "https://example.com/cat.png"
      Oneboxer.stubs(:cached_onebox).with(url).returns(Onebox::Engine::ImageOnebox.new(url).to_html)
      post_analyzer = PostAnalyzer.new(url, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(1)
    end

    it "counts uncached external media oneboxes" do
      raw =
        "https://example.com/cat.png\n\nhttps://example.com/clip.mp4\n\nhttps://example.com/song.mp3"
      post_analyzer = PostAnalyzer.new(raw, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(3)
    end

    it "counts local video uploads oneboxes" do
      raw = "#{Discourse.base_url}/uploads/default/original/1X/#{"a" * 40}.mp4"
      post_analyzer = PostAnalyzer.new(raw, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(1)
    end

    it "doesn't count local image uploads oneboxes" do
      raw = "#{Discourse.base_url}/uploads/default/original/1X/#{"a" * 40}.png"
      post_analyzer = PostAnalyzer.new(raw, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "doesn't count links to media" do
      raw = "[a](upload://abc.png) [b](https://example.com/cat.png)"
      post_analyzer = PostAnalyzer.new(raw, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end

    it "doesn't count images in rich oneboxes" do
      url = "https://example.com/article"
      Oneboxer
        .stubs(:cached_onebox)
        .with(url)
        .returns("<aside class='onebox'><img src='https://example.com/thumb.png'></aside>")
      post_analyzer = PostAnalyzer.new(url, default_topic_id)
      expect(post_analyzer.embedded_media_count).to eq(0)
    end
  end

  describe ".embedded_media_keys" do
    def media_keys(html)
      described_class.embedded_media_keys(Nokogiri::HTML5.fragment(html))
    end

    it "keys media by its outermost container" do
      keys = media_keys(<<~HTML)
          <picture><img src="/a.png"><img src="/b.png"></picture>
          <video src="/c.mp4"><img src="/d.png"></video>
        HTML

      expect(keys.tally.values).to eq([2, 2])
    end

    it "distinguishes nested media from the same markup kept as text" do
      video = '<video><iframe><video src="/a.mp4"></video></iframe></video>'

      expect(media_keys("<svg>#{video}</svg>") & media_keys(video)).to be_empty
    end

    it "distinguishes nested media from elements with a prefixed name" do
      svg_video = '<video><svg><video src="/a.mp4"></video></svg></video>'
      prefixed = '<video><svg:svg><svg:video src="/a.mp4"></svg:video></svg:svg></video>'

      expect(
        media_keys("<div>#{svg_video}</div>") & media_keys("<div>#{prefixed}</div>"),
      ).to be_empty
    end

    it "keeps the key when a container with an inline svg moves" do
      link = '<a class="onebox" href="/a"><svg></svg><img src="/a.png"></a>'

      expect(media_keys("<p>#{link}</p>")).to eq(media_keys(link))
    end

    it "ignores a picture that is not the direct parent of its media" do
      linked_image = '<picture><a href="/gallery"><img src="/a.png"> %s</a></picture>'

      expect(media_keys(linked_image % "Bird")).to eq(media_keys(linked_image % "Oiseau"))
    end

    it "changes the key when a surrounding onebox link changes" do
      svg_link = %(<svg><a class="other\tonebox" href="%s"><video src="/a.mp4"></video></a></svg>)

      expect(media_keys(svg_link % "/old")).not_to eq(media_keys(svg_link % "/new"))
    end

    it "ignores cosmetic attributes" do
      expect(media_keys('<img src="/a.png" alt="a" width="1">')).to eq(
        media_keys('<img src="/a.png" title="b">'),
      )
      expect(media_keys('<svg><video xlink:title="a"></video></svg>')).to eq(
        media_keys("<svg><video></video></svg>"),
      )
    end
  end

  describe "link_count" do
    let(:raw_post_one_link_md) { "[sherlock](http://www.bbc.co.uk/programmes/b018ttws)" }
    let(:raw_post_two_links_html) do
      "<a href='http://discourse.org'>discourse</a> <a href='http://twitter.com'>twitter</a>"
    end
    let(:raw_post_with_mentions) { "hello @novemberkilo how are you doing?" }
    let(:raw_post_with_anchors) { "# hello world" }
    let(:raw_post_with_hashtags) do
      "a category #{Fabricate(:category).slug} and a tag #{Fabricate(:tag).name}"
    end

    it "returns 0 links for an empty post" do
      post_analyzer = PostAnalyzer.new("Hello world", nil)
      expect(post_analyzer.link_count).to eq(0)
    end

    it "returns 0 links for a post with mentions" do
      post_analyzer = PostAnalyzer.new(raw_post_with_mentions, default_topic_id)
      expect(post_analyzer.link_count).to eq(0)
    end

    it "returns 0 links for a post with anchors" do
      post_analyzer = PostAnalyzer.new(raw_post_with_anchors, default_topic_id)
      expect(post_analyzer.link_count).to eq(0)
    end

    it "returns zero links for a post with hashtags" do
      SiteSetting.tagging_enabled = true
      post_analyzer = PostAnalyzer.new(raw_post_with_hashtags, default_topic_id)
      expect(post_analyzer.link_count).to eq(0)
    end

    it "returns links with href=''" do
      post_analyzer = PostAnalyzer.new('<a href="">Hello world</a>', nil)
      expect(post_analyzer.link_count).to eq(1)
    end

    it "finds links from markdown" do
      Oneboxer.stubs :onebox
      post_analyzer = PostAnalyzer.new(raw_post_one_link_md, default_topic_id)
      expect(post_analyzer.link_count).to eq(1)
    end

    it "finds links from HTML" do
      post_analyzer = PostAnalyzer.new(raw_post_two_links_html, default_topic_id)
      post_analyzer.cook(raw_post_two_links_html, {})
      expect(post_analyzer.found_oneboxes?).to be(false)
      expect(post_analyzer.link_count).to eq(2)
    end
  end

  describe "raw_mentions" do
    it "returns an empty array with no matches" do
      post_analyzer = PostAnalyzer.new("Hello Jake and Finn!", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq([])
    end

    it "returns lowercase unique versions of the mentions" do
      post_analyzer = PostAnalyzer.new("@Jake @Finn @Jake", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(%w[jake finn])
    end

    it "ignores pre" do
      # note, CommonMark has rules for dealing with HTML, if your paragraph starts with it
      # it will no longer be an "inline" so this means that @Finn in this case would not be a mention
      post_analyzer = PostAnalyzer.new(". <pre>@Jake</pre> @Finn", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["finn"])
    end

    it "catches content between pre tags" do
      post_analyzer = PostAnalyzer.new(". <pre>hello</pre> @Finn <pre></pre>", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["finn"])
    end

    it "ignores code" do
      post_analyzer = PostAnalyzer.new("@Jake `@Finn`", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["jake"])
    end

    it "ignores code in markdown-formatted code blocks" do
      post_analyzer = PostAnalyzer.new("    @Jake @Finn\n@Ryan", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["ryan"])
    end

    it "ignores quotes" do
      post_analyzer =
        PostAnalyzer.new("[quote=\"Evil Trout\"]\n@Jake\n[/quote]\n @Finn", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["finn"])
    end

    it "ignores group mentions in quotes" do
      Fabricate(:group, name: "team")
      Fabricate(:group, name: "mods")
      post_analyzer =
        PostAnalyzer.new("[quote=\"Evil Trout\"]\n@team\n[/quote]\n @mods", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["mods"])
    end

    it "ignores oneboxes" do
      post_analyzer = PostAnalyzer.new("Hello @Jake\n#{url}", default_topic_id)
      post_analyzer.stubs(:cook).returns(
        "<p>Hello <span class=\"mention\">@Jake</span><br><a href=\"https://twitter.com/evil_trout/status/345954894420787200\" class=\"onebox\" target=\"_blank\" rel=\"nofollow noopener\">@Finn</a></p>",
      )
      expect(post_analyzer.raw_mentions).to eq(["jake"])
    end

    it "handles underscore in username" do
      post_analyzer = PostAnalyzer.new("@Jake @Finn @Jake_Old", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(%w[jake finn jake_old])
    end

    it "handles hyphen in groupname" do
      post_analyzer = PostAnalyzer.new("@org-board", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(["org-board"])
    end

    it "ignores emails" do
      post_analyzer = PostAnalyzer.new("1@test.com 1@best.com @best @not", default_topic_id)
      expect(post_analyzer.raw_mentions).to eq(%w[best not])
    end
  end
end
