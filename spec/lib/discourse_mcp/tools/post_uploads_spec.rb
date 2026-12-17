# frozen_string_literal: true

RSpec.describe DiscourseMcp::Tools::ReadPostUpload do
  fab!(:user)
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic:) }
  fab!(:image) { Fabricate(:image_upload, width: 40, height: 30) }
  let(:pdf) { Fabricate(:upload, original_filename: "manual.pdf", extension: "pdf") }

  let(:scopes) { [DiscourseMcp::Scopes::CONTENT_READ] }
  let(:request_context) do
    DiscourseMcp::RequestContext.new(
      McpOauthAccessToken.new(authorization: McpOauthAuthorization.new(user:), user:, scopes:),
    )
  end

  before do
    SiteSetting.authorized_extensions = "jpg|png|pdf|mp4"
    UploadReference.create!(target: post, upload: image)
    UploadReference.create!(target: post, upload: pdf)
  end

  def listed_short_urls
    DiscourseMcp::Tools::GetPost
      .call(arguments: { "post_id" => post.id }, request_context:)
      .dig(:structuredContent, :uploads)
      .map { |upload| upload[:short_url] }
  end

  def read(reference, post_id: post.id)
    described_class.call(
      arguments: {
        "post_id" => post_id,
        "upload" => reference,
      },
      request_context:,
    )
  end

  it "lists the post's uploads when reading the post" do
    result =
      DiscourseMcp::Tools::GetPost.call(
        arguments: {
          "post_id" => post.id,
        },
        request_context:,
      ).fetch(:structuredContent)

    expect(result[:uploads]).to contain_exactly(
      include(short_url: image.short_url, kind: "image", mime_type: "image/png", secure: false),
      include(short_url: pdf.short_url, kind: "file", mime_type: "application/pdf"),
    )
    expect(
      JSONSchemer.schema(DiscourseMcp::Tools::GetPost::OUTPUT_SCHEMA).valid?(
        result.deep_stringify_keys,
      ),
    ).to eq(true)
  end

  it "returns an image as image content without structured content" do
    result = read(image.short_url)

    expect(result).not_to have_key(:structuredContent)
    expect(result[:content].map { |block| block[:type] }).to eq(%w[text image resource_link])
    image_block = result[:content].second
    expect(image_block[:mimeType]).to eq("image/png")
    expect(Base64.strict_decode64(image_block[:data])).to eq(
      File.binread(Discourse.store.path_for(image)),
    )
  end

  it "resizes large images" do
    large = Fabricate(:large_image_upload).reload
    UploadReference.create!(target: post, upload: large)

    result = read(large.short_url)

    image_block = result[:content].find { |block| block[:type] == "image" }
    expect(FastImage.size(StringIO.new(Base64.strict_decode64(image_block[:data])))).to eq(
      [1568, 1568],
    )
    expect(JSON.parse(result[:content].first[:text])["notes"]).to include(
      "image resized to 1568x1568",
    )
  end

  it "returns other files as a link" do
    result = read(pdf.short_url)

    expect(result[:content].map { |block| block[:type] }).to eq(%w[text resource_link])
    expect(result[:content].last).to include(
      uri: DiscourseMcp::Tools::PostUploads.absolute_url(pdf.url),
      name: "manual.pdf",
      mimeType: "application/pdf",
    )
  end

  it "returns a video as a link plus its thumbnail" do
    video = Fabricate(:video_upload)
    thumbnail = Fabricate(:image_upload, original_filename: "#{video.sha1}.png").reload
    UploadReference.create!(target: post, upload: video)
    UploadReference.create!(target: post, upload: thumbnail)

    result = read(video.short_url)

    expect(result[:content].map { |block| block[:type] }).to eq(%w[text image resource_link])
    expect(result[:content].last).to include(name: "video.mp4", mimeType: "video/mp4")
    expect(Base64.strict_decode64(result[:content].second[:data])).to eq(
      File.binread(Discourse.store.path_for(thumbnail)),
    )
  end

  it "downloads images from S3 that are larger than a kilobyte" do
    setup_s3
    s3_image =
      Fabricate(
        :upload_s3,
        original_filename: "logo.jpg",
        extension: "jpg",
        width: 512,
        height: 512,
        filesize: 26_729,
      )
    UploadReference.create!(target: post, upload: s3_image)
    stub_request(:get, s3_image.url).to_return(
      status: 200,
      body: file_from_fixtures("logo.jpg").read,
    )

    result = read(s3_image.short_url)

    expect(result[:content].map { |block| block[:type] }).to eq(%w[text image resource_link])
  end

  it "hides uploads whose access control post the user cannot see" do
    hidden_post = Fabricate(:post, topic: Fabricate(:private_message_topic))
    image.update!(access_control_post: hidden_post)

    listed =
      DiscourseMcp::Tools::GetPost.call(arguments: { "post_id" => post.id }, request_context:).dig(
        :structuredContent,
        :uploads,
      )

    expect(listed.map { |upload| upload[:short_url] }).to contain_exactly(pdf.short_url)
    expect { read(image.short_url) }.to raise_error(
      DiscourseMcp::ToolError,
      I18n.t("mcp.errors.upload_not_found"),
    )
  end

  it "hides uploads bound to a private message without the private message scope" do
    pm_post = Fabricate(:post, topic: Fabricate(:private_message_topic, user:))
    image.update!(access_control_post: pm_post)

    expect(listed_short_urls).to contain_exactly(pdf.short_url)
    expect { read(image.short_url) }.to raise_error(
      DiscourseMcp::ToolError,
      I18n.t("mcp.errors.upload_not_found"),
    )
  end

  context "with the private message scope" do
    let(:scopes) do
      [DiscourseMcp::Scopes::CONTENT_READ, DiscourseMcp::Scopes::PRIVATE_MESSAGES_READ]
    end

    it "lists uploads bound to a private message the user can see" do
      pm_post = Fabricate(:post, topic: Fabricate(:private_message_topic, user:))
      image.update!(access_control_post: pm_post)

      expect(listed_short_urls).to contain_exactly(image.short_url, pdf.short_url)
    end
  end

  it "lists secure uploads with their secure URL rather than the CDN URL" do
    setup_s3
    SiteSetting.s3_cdn_url = "https://cdn.example.com"
    SiteSetting.secure_uploads = true
    secure = Fabricate(:upload_s3, secure: true)
    UploadReference.create!(target: post, upload: secure)

    listed =
      DiscourseMcp::Tools::GetPost
        .call(arguments: { "post_id" => post.id }, request_context:)
        .dig(:structuredContent, :uploads)
        .find { |upload| upload[:short_url] == secure.short_url }

    expect(listed[:url]).to start_with("#{Discourse.base_url}/secure-uploads/")
  end

  it "runs outside the web request" do
    expect(DiscourseMcp.registry.find(:tool, "discourse_read_post_upload")).to be_deferred
  end

  it "only reads uploads referenced by the post" do
    other = Fabricate(:image_upload)

    expect { read(other.short_url) }.to raise_error(
      DiscourseMcp::ToolError,
      I18n.t("mcp.errors.upload_not_found"),
    )
  end

  it "does not read uploads from posts the user cannot see" do
    private_post = Fabricate(:post, topic: Fabricate(:private_message_topic))
    UploadReference.create!(target: private_post, upload: image)

    expect { read(image.short_url, post_id: private_post.id) }.to raise_error(
      DiscourseMcp::ToolError,
      I18n.t("mcp.errors.post_not_found"),
    )
  end

  it "refuses secure uploads" do
    SiteSetting.stubs(:secure_uploads?).returns(true)
    image.update_column(:secure, true)

    expect { read(image.short_url) }.to raise_error(
      DiscourseMcp::ToolError,
      I18n.t("mcp.errors.secure_upload_not_supported"),
    )
  end
end
