# frozen_string_literal: true

RSpec.describe "blocked hotlinked media" do
  fab!(:author) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:topic)

  before do
    SiteSetting.block_hotlinked_media = true
    SiteSetting.download_remote_images_to_local = false
    SiteSetting.newuser_max_embedded_media = 20
    Jobs.run_immediately!
    stub_image_size
  end

  def create_post(raw)
    sign_in(author)
    post "/posts.json", params: { raw:, topic_id: topic.id, typing_duration_msecs: 10_000 }
    expect(response).to have_http_status(:ok), response.body
    Post.find(response.parsed_body["id"])
  end

  def cooked_for(post)
    sign_out
    get "/t/#{post.topic_id}.json"
    expect(response).to have_http_status(:ok)

    posts = response.parsed_body["post_stream"]["posts"]
    posts.find { |served| served["id"] == post.id }["cooked"]
  end

  def media_sources(html)
    doc = Nokogiri::HTML5.fragment(html)
    doc
      .css("img[src], source[src], source[srcset], track[src], video[poster], div[data-video-src]")
      .map { |el| el["src"] || el["srcset"] || el["poster"] || el["data-video-src"] }
  end

  it "blocks protocol-relative media and posters hosted elsewhere" do
    post = create_post(<<~RAW)
      <video controls><source src="//evil.example/video.mp4"></video>

      <video controls><source src="//evil.example/video.mp4"><track src="//evil.example/subtitles.vtt"></video>

      <picture><source srcset="//evil.example/picture.gif 1x"><img src="//evil.example/fallback.png"></picture>

      ![alt text|audio](//evil.example/audio.mp3)

      ![alt text|video](//evil.example/video-placeholder.mp4)

      <video controls poster="https://evil.example/poster.png"></video>
    RAW

    cooked = cooked_for(post)

    expect(media_sources(cooked).grep(/evil\.example/)).to be_empty

    placeholders = Nokogiri::HTML5.fragment(cooked).css("a.blocked-hotlinked-placeholder")
    expect(placeholders.map { |el| el["href"] }).to contain_exactly(
      "//evil.example/video.mp4",
      "//evil.example/video.mp4",
      "//evil.example/picture.gif",
      "//evil.example/fallback.png",
      "//evil.example/audio.mp3",
      "//evil.example/video-placeholder.mp4",
      "https://evil.example/poster.png",
    )
  end

  it "still allows site-generated protocol-relative URLs" do
    SiteSetting.block_hotlinked_media_exceptions = "https://cdn.example.com"

    post = create_post(<<~RAW)
      <img src="//test.localhost/images/blah.png">

      <img src="/assets/images/blah.png">

      <img src="//cdn.example.com/allowed.png">

      <img src="//cdn.example.com.malicious.example/allowed.png">

      <img src="//evil.example/blocked.png">
    RAW

    cooked = cooked_for(post)
    sources = media_sources(cooked)

    expect(sources).to include("//test.localhost/images/blah.png")
    expect(sources).to include("//test.localhost/assets/images/blah.png")
    expect(sources).to include("//cdn.example.com/allowed.png")
    expect(sources).not_to include("//cdn.example.com.malicious.example/allowed.png")
    expect(sources).not_to include("//evil.example/blocked.png")
  end

  it "still allows protocol-relative uploads served from the upload store" do
    setup_s3
    upload = Fabricate(:upload_s3)

    post = create_post("![](#{upload.url})")

    expect(media_sources(cooked_for(post))).to include(upload.url)
  end

  it "still allows uploads served from the configured s3 cdn" do
    setup_s3
    SiteSetting.s3_cdn_url = "https://cdn.example.com"
    upload = Fabricate(:upload_s3)
    path = URI.parse(upload.url).path
    absolute = "https://cdn.example.com#{path}"
    protocol_relative = "//cdn.example.com#{path}"

    post = create_post("![](#{absolute})\n\n![](#{protocol_relative})")

    sources = media_sources(cooked_for(post))
    expect(sources).to include(absolute)
    expect(sources).to include(protocol_relative)
  end

  it "replaces every blocked child of a video container" do
    post = create_post(<<~RAW)
      <div class="video-container"><video><source src="//evil.example/video.mp4"><track src="//evil.example/subtitles.vtt"></video></div>
    RAW

    placeholders =
      Nokogiri::HTML5
        .fragment(cooked_for(post))
        .css("a.blocked-hotlinked-placeholder")
        .map { |el| el["href"] }

    expect(placeholders).to eq(["//evil.example/video.mp4"])
  end

  it "does not link blocked media to unsafe URLs" do
    post = create_post(<<~RAW)
      <video controls poster="javascript:alert(document.domain)"></video>

      <div data-video-src="javascript:alert(document.domain)"></div>
    RAW

    cooked = cooked_for(post)
    doc = Nokogiri::HTML5.fragment(cooked)

    expect(cooked).not_to include("javascript:")
    expect(doc.css("a[href]")).to be_empty
    expect(doc.css("video[poster]")).to be_empty
  end
end
