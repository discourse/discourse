# frozen_string_literal: true

RSpec.describe "hotlinked media blocking" do
  fab!(:user)
  let(:hotlinked_url) { "http://example.com/images/2/2e/Longcat1.png" }
  let(:onebox_url) { "http://example.com/onebox" }
  let(:png) do
    Base64.decode64(
      "R0lGODlhAQABALMAAAAAAIAAAACAAICAAAAAgIAAgACAgMDAwICAgP8AAAD/AP//AAAA//8A/wD//wBiZCH5BAEAAA8ALAAAAAABAAEAAAQC8EUAOw==",
    )
  end

  before do
    SiteSetting.download_remote_images_to_local = false
    stub_request(:get, hotlinked_url).to_return(
      body: png,
      headers: {
        "Content-Type" => "image/png",
      },
    )
    stub_image_size
  end

  it "normally allows hotlinked images" do
    post = Fabricate(:post, raw: "<img src='#{hotlinked_url}'>")
    expect(post.cooked).to have_tag("img", with: { "src" => hotlinked_url })
  end

  context "with hotlinked media blocked, before post-processing" do
    before do
      SiteSetting.block_hotlinked_media = true
      Oneboxer.stubs(:cached_onebox).returns(
        "<aside class='onebox'><img src='#{hotlinked_url}'></aside>",
      )
    end

    it "blocks hotlinked images" do
      post = Fabricate(:post, raw: "<img src='#{hotlinked_url}'>")
      expect(post.cooked).not_to have_tag("img[src]")
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => hotlinked_url,
        },
      )
    end

    it "blocks hotlinked videos with src" do
      post = Fabricate(:post, raw: "![alt text|video](#{hotlinked_url})")
      expect(post.cooked).not_to have_tag("video source[src]")
      expect(post.cooked).to have_tag(
        "div",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => hotlinked_url,
        },
      )
    end

    it "blocks hotlinked videos with srcset" do
      srcset = "#{hotlinked_url} 1x,https://example.com 2x"
      post = Fabricate(:post, raw: "<video><source srcset='#{srcset}'></video>")
      expect(post.cooked).not_to have_tag("video source[srcset]")
      expect(post.cooked).to have_tag(
        "video source",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRCSET_ATTR => srcset,
        },
      )
    end

    it "blocks hotlinked audio" do
      post = Fabricate(:post, raw: "![alt text|audio](#{hotlinked_url})")
      expect(post.cooked).not_to have_tag("audio source[src]")
      expect(post.cooked).to have_tag(
        "audio source",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => hotlinked_url,
        },
      )
    end

    it "blocks hotlinked onebox content when cached (post_analyzer)" do
      post = Fabricate(:post, raw: "#{onebox_url}")
      expect(post.cooked).not_to have_tag("img[src]")
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => hotlinked_url,
        },
      )
    end

    it "allows relative URLs" do
      src = "/assets/images/blah.png"
      post = Fabricate(:post, raw: "![](#{src})")
      expect(post.cooked).to have_tag("img", with: { src: src })
    end

    it "allows data URIs" do
      src = "data:image/png;base64,abcde"
      post = Fabricate(:post, raw: "![](#{src})")
      expect(post.cooked).to have_tag("img", with: { src: src })
    end

    it "blocks protocol-relative URLs" do
      post = Fabricate :post, raw: <<~RAW
        <img src="//evil.example/image.png">

        <video><source srcset="//evil.example/image.gif 1x"></video>

        <video><source src="//evil.example/video.mp4"></video>

        <video><track src="//evil.example/subtitles.vtt"></video>

        ![alt text|video](//evil.example/video-placeholder.mp4)

        ![alt text|audio](//evil.example/audio.mp3)

        [img]//evil.example/bbcode-image.png[/img]
      RAW

      expect(post.cooked).not_to have_tag("img[src]")
      expect(post.cooked).not_to have_tag("source[src]")
      expect(post.cooked).not_to have_tag("source[srcset]")
      expect(post.cooked).not_to have_tag("track[src]")

      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/image.png",
        },
      )
      expect(post.cooked).to have_tag("source[#{PrettyText::BLOCKED_HOTLINKED_SRCSET_ATTR}]")
      expect(post.cooked).to have_tag(
        "video source",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/video.mp4",
        },
      )
      expect(post.cooked).to have_tag(
        "video track",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/subtitles.vtt",
        },
      )
      expect(post.cooked).to have_tag(
        "div",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/video-placeholder.mp4",
        },
      )
      expect(post.cooked).to have_tag(
        "audio source",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/audio.mp3",
        },
      )
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/bbcode-image.png",
        },
      )
    end

    it "blocks hotlinked video posters but keeps local ones" do
      post = Fabricate :post, raw: <<~RAW
        <video controls poster="http://evil.example/poster.png"></video>

        <video controls poster="//evil.example/protocol-relative-poster.png"></video>

        <video controls poster="/images/poster.png"></video>
      RAW

      expect(post.cooked).not_to have_tag("video[poster^='http']")
      expect(post.cooked).not_to have_tag("video[poster^='//']")
      expect(post.cooked).to have_tag("video", with: { "poster" => "/images/poster.png" })
      expect(post.cooked).to have_tag(
        "video",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "http://evil.example/poster.png",
        },
      )
      expect(post.cooked).to have_tag(
        "video",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//evil.example/protocol-relative-poster.png",
        },
      )
    end

    it "removes only hotlinked video thumbnails" do
      post = Fabricate :post, raw: <<~RAW
        <div class="video-placeholder-container" data-video-src="/uploads/a.mp4" data-thumbnail-src="#{hotlinked_url}"></div>

        <div class="video-placeholder-container" data-video-src="/uploads/b.mp4" data-thumbnail-src="/uploads/b.png"></div>
      RAW

      videos = Nokogiri::HTML5.fragment(post.cooked).css(".video-placeholder-container")

      expect(videos.map { |video| [video["data-video-src"], video["data-thumbnail-src"]] }).to eq(
        [["/uploads/a.mp4", nil], %w[/uploads/b.mp4 /uploads/b.png]],
      )
    end

    it "allows site-generated protocol-relative URLs such as quote avatars" do
      md = <<~MD
        [quote="#{user.username}, post:123, topic:456, full:true"]
        ddd
        [/quote]
      MD

      expect(PrettyText.cook(md)).to include("//test.localhost/letter_avatar_proxy")
    end

    it "allows protocol-relative uploads served from the upload store" do
      setup_s3
      upload = Fabricate(:upload_s3)

      post = Fabricate(:post, raw: "![](#{upload.url})")

      expect(post.cooked).to have_tag("img", with: { "src" => upload.url })
    end

    it "allows the protocol-relative form of an exception" do
      SiteSetting.block_hotlinked_media_exceptions = "https://example.com"

      post = Fabricate :post, raw: <<~RAW
        ![](//example.com/myimage.png)
        ![](//example.com.malicious.com/myimage.png)
      RAW

      expect(post.cooked).to have_tag("img", with: { "src" => "//example.com/myimage.png" })
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "//example.com.malicious.com/myimage.png",
        },
      )
    end

    it "allows an exception" do
      post = Fabricate :post, raw: <<~RAW
        ![](https://example.com)
        ![](https://example.com/myimage.png)
        ![](https://example.com.malicious.com/myimage.png)
        ![](https://malicious.invalid/https://example.com)
      RAW

      expect(post.cooked).not_to have_tag("img[src]")

      SiteSetting.block_hotlinked_media_exceptions = "https://example.com"

      post.rebake!
      post.reload
      expect(post.cooked).to have_tag("img", with: { "src" => "https://example.com" })
      expect(post.cooked).to have_tag("img", with: { "src" => "https://example.com/myimage.png" })
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "https://example.com.malicious.com/myimage.png",
        },
      )
      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => "https://malicious.invalid/https://example.com",
        },
      )
    end

    it "allows multiple exceptions" do
      post = Fabricate :post, raw: <<~RAW
        ![](https://example.com)
        ![](https://exampleb.com/myimage.png)
      RAW

      expect(post.cooked).not_to have_tag("img[src]")

      SiteSetting.block_hotlinked_media_exceptions = "https://example.com|https://exampleb.com"

      post.rebake!
      post.reload
      expect(post.cooked).to have_tag("img", with: { "src" => "https://example.com" })
      expect(post.cooked).to have_tag("img", with: { "src" => "https://exampleb.com/myimage.png" })
    end

    it "allows external system avatars in quotes" do
      SiteSetting.external_system_avatars_url =
        "https://avatars.example.com/v4/letter/{first_letter}/{color}/{size}.png"
      user = Fabricate(:user, uploaded_avatar_id: nil)

      post = Fabricate(:post, raw: "[quote=\"#{user.username}, post:1, topic:1\"]\nHi\n[/quote]")

      expect(post.cooked).to have_tag("img.avatar[src^='https://avatars.example.com/v4/letter/']")
    end

    it "still blocks other images from the external system avatars host" do
      SiteSetting.external_system_avatars_url =
        "https://avatars.example.com/v4/letter/{first_letter}/{color}/{size}.png"
      src = "https://avatars.example.com/v4/letter/x/000000/48.png"

      post = Fabricate(:post, raw: "![](#{src})")

      expect(post.cooked).to have_tag(
        "img",
        with: {
          PrettyText::BLOCKED_HOTLINKED_SRC_ATTR => src,
        },
      )
    end
  end

  context "with hotlinked media blocked, with post-processing" do
    before do
      SiteSetting.block_hotlinked_media = true
      Jobs.run_immediately!
      Oneboxer.stubs(:onebox).returns("<aside class='onebox'><img src='#{hotlinked_url}'></aside>")
    end

    it "renders placeholders for all media types (CookedPostProcessor)" do
      post = Fabricate :post, raw: <<~RAW
        <img src='#{hotlinked_url}'>

        ![alt text|video](#{hotlinked_url})

        ![alt text|audio](#{hotlinked_url})

        #{onebox_url}
      RAW
      post.rebake!
      post.reload
      expect(post.cooked).not_to have_tag("img")
      expect(post.cooked).not_to have_tag("video")
      expect(post.cooked).not_to have_tag("audio")
      expect(post.cooked).to have_tag(
        "a.blocked-hotlinked-placeholder[href^='http://example.com'][rel='noopener nofollow ugc']",
        count: 4,
      )
    end
  end

  context "with hotlinked media blocked, and download_remote_images_to_local enabled" do
    before do
      SiteSetting.block_hotlinked_media = true
      SiteSetting.download_remote_images_to_local = true
      Jobs::PullHotlinkedImages.any_instance.stubs(:available_disk_space).returns(100)
      Oneboxer.stubs(:onebox).returns("<aside class='onebox'><img src='#{hotlinked_url}'></aside>")
      Jobs.run_immediately!
    end

    it "can still download remote images after they're blocked" do
      post = Fabricate :post, raw: <<~RAW
        <img src='#{hotlinked_url}'>

        #{onebox_url}
      RAW
      post.rebake!
      post.reload
      expect(post.uploads.count).to eq(1)
      upload = post.uploads.first
      expect(post.cooked).to have_tag("img", count: 2)
      expect(post.cooked).to have_tag("img[src$=\"#{upload.url}\"]", count: 2)
    end
  end
end
