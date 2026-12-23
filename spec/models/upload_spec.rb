# frozen_string_literal: true

RSpec.describe Upload do
  let(:upload) { build(:upload) }
  let(:user_id) { 1 }

  let(:image_filename) { "logo.png" }
  let(:image) { file_from_fixtures(image_filename) }

  let(:image_svg_filename) { "image.svg" }
  let(:image_svg) { file_from_fixtures(image_svg_filename) }

  let(:huge_image_filename) { "huge.jpg" }
  let(:huge_image) { file_from_fixtures(huge_image_filename) }

  let(:attachment_path) { __FILE__ }
  let(:attachment) { File.new(attachment_path) }

  it { is_expected.to have_many(:badges).dependent(:nullify) }

  describe ".fetch_from" do
    subject(:record) { described_class.fetch_from(sha1:, url:) }

    fab!(:upload)

    let(:url) { upload.url }

    context "when sha1 is present" do
      context "when there is a matching upload for this SHA1" do
        let(:sha1) { upload.sha1 }

        it "returns the record" do
          expect(record).to eq(upload)
        end
      end

      context "when there is no matching upload for this SHA1" do
        let(:sha1) { "non-existent" }

        it "fetches the record using the provided URL" do
          expect(record).to eq(upload)
        end
      end
    end

    context "when sha1 is blank" do
      let(:sha1) { "" }

      it "fetches the record using the provided URL" do
        expect(record).to eq(upload)
      end
    end
  end

  describe ".with_no_non_post_relations" do
    it "does not find non-post related uploads" do
      post_upload = Fabricate(:upload)
      post =
        Fabricate(
          :post,
          raw: "<img src='#{post_upload.url}'>",
          user: Fabricate(:user, refresh_auto_groups: true),
        )
      post.link_post_uploads

      badge_upload = Fabricate(:upload)
      Fabricate(:badge, image_upload: badge_upload)

      avatar_upload = Fabricate(:upload)
      Fabricate(:user, uploaded_avatar: avatar_upload)

      site_setting_upload = Fabricate(:upload)
      SiteSetting.create!(
        name: "logo",
        data_type: SiteSettings::TypeSupervisor.types[:upload],
        value: site_setting_upload.id,
      )

      upload_ids = Upload.by_users.with_no_non_post_relations.pluck(:id)
      expect(upload_ids).to eq([post_upload.id])
    end
  end

  describe "video conversion" do
    let(:user) { Fabricate(:user) }

    before do
      # Add mp4 to authorized extensions for video uploads
      extensions = SiteSetting.authorized_extensions.split("|")
      SiteSetting.authorized_extensions = (extensions | ["mp4"]).join("|")

      SiteSetting.video_conversion_service = "aws_mediaconvert"
      SiteSetting.mediaconvert_role_arn = "arn:aws:iam::123456789012:role/MediaConvertRole"
      SiteSetting.enable_s3_uploads = true
      SiteSetting.s3_use_iam_profile = true
      SiteSetting.video_conversion_enabled = true
    end

    context "when video conversion is enabled" do
      it "enqueues a convert_video job for supported video files on create" do
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)

        upload = nil
        expect_enqueued_with(job: :convert_video, args: {}) do
          upload = Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)
        end
        expect_job_enqueued(job: :convert_video, args: { upload_id: upload.id })
      end

      it "does not enqueue a convert_video job for unsupported video files" do
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(false)

        expect_not_enqueued_with(job: :convert_video) do
          Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)
        end
      end

      it "does not enqueue a convert_video job when video conversion is disabled" do
        SiteSetting.video_conversion_enabled = false
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)

        expect_not_enqueued_with(job: :convert_video) do
          Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)
        end
      end

      it "does not enqueue a convert_video job when S3 uploads are disabled" do
        SiteSetting.enable_s3_uploads = false
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)

        expect_not_enqueued_with(job: :convert_video) do
          Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)
        end
      end

      it "does not enqueue a convert_video job for non-video files" do
        expect_not_enqueued_with(job: :convert_video) do
          Fabricate(:upload, original_filename: "image.png", extension: "png", user: user)
        end
      end

      it "does not enqueue a convert_video job if OptimizedVideo already exists" do
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)
        allow(FileHelper).to receive(:is_supported_video?).with("video_converted.mp4").and_return(
          true,
        )

        # Create original upload
        upload = Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)

        # Create OptimizedVideo record for the original upload
        optimized_video = Fabricate(:optimized_video, upload: upload)

        # Update the original upload to trigger after_commit
        expect_not_enqueued_with(job: :convert_video) { upload.update!(filesize: 12_345) }
      end

      it "does not enqueue a convert_video job on update, only on create" do
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)

        upload = Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)

        # Update the upload - should not trigger video conversion since it's after_create, not after_update
        expect_not_enqueued_with(job: :convert_video) { upload.update!(filesize: 12_345) }
      end

      it "does not enqueue a convert_video job for optimized video uploads to prevent infinite loop" do
        allow(FileHelper).to receive(:is_supported_video?).with("small.mp4").and_return(true)
        allow(FileHelper).to receive(:is_supported_video?).with("video_converted.mp4").and_return(
          true,
        )

        # Create original upload
        upload = Fabricate(:upload, original_filename: "small.mp4", extension: "mp4", user: user)

        # Use OptimizedVideo.create_for to simulate the real flow
        # This creates the optimized upload and then the OptimizedVideo record
        optimized_video = nil
        optimized_upload = nil
        expect_not_enqueued_with(job: :convert_video) do
          optimized_video =
            OptimizedVideo.create_for(
              upload,
              "video_converted.mp4",
              user.id,
              filesize: 1000,
              sha1: "abcdef1234567890",
              url: "https://example.com/video_converted.mp4",
              adapter: "aws_mediaconvert",
            )
        end

        expect(optimized_video).not_to be_nil
      end

      it "enqueues a convert_video job for user uploads with _converted in filename" do
        allow(FileHelper).to receive(:is_supported_video?).with(
          "my_video_converted.mp4",
        ).and_return(true)

        # User uploads a file with "_converted" in the name - should still be converted
        upload = nil
        expect_enqueued_with(job: :convert_video, args: {}) do
          upload =
            Fabricate(
              :upload,
              original_filename: "my_video_converted.mp4",
              extension: "mp4",
              user: user,
            )
        end
        expect_job_enqueued(job: :convert_video, args: { upload_id: upload.id })
      end
    end
  end

  describe ".create_thumbnail!" do
    it "does not create a thumbnail when disabled" do
      SiteSetting.create_thumbnails = false
      OptimizedImage.expects(:create_for).never
      upload.create_thumbnail!(100, 100)
    end

    it "creates a thumbnail" do
      upload = Fabricate(:upload)
      thumbnail = Fabricate(:optimized_image, upload: upload)
      SiteSetting.expects(:create_thumbnails?).returns(true)
      OptimizedImage.expects(:create_for).returns(thumbnail)
      upload.create_thumbnail!(100, 100)
      upload.reload
      expect(upload.optimized_images.count).to eq(1)
    end
  end

  it "supports <style> element in SVG" do
    SiteSetting.authorized_extensions = "svg"

    upload = UploadCreator.new(image_svg, image_svg_filename).create_for(user_id)
    expect(upload.valid?).to eq(true)

    path = Discourse.store.path_for(upload)
    expect(File.read(path)).to match(/<style>/)
  end

  it "can reconstruct dimensions on demand" do
    SiteSetting.max_image_megapixels = 85
    upload = UploadCreator.new(huge_image, "image.png").create_for(user_id)

    upload.update_columns(width: nil, height: nil, thumbnail_width: nil, thumbnail_height: nil)

    upload = Upload.find(upload.id)

    expect(upload.width).to eq(8900)
    expect(upload.height).to eq(8900)

    upload.reload
    expect(upload.read_attribute(:width)).to eq(8900)

    upload.update_columns(width: nil, height: nil, thumbnail_width: nil, thumbnail_height: nil)

    expect(upload.thumbnail_width).to eq(500)
    expect(upload.thumbnail_height).to eq(500)
  end

  describe "#fix_dimensions!" do
    it "persists SVG dimensions and thumbnail dimensions" do
      upload = Fabricate(:upload, extension: "svg", width: nil, height: nil)
      file = file_from_fixtures("tiny.svg")
      upload.update!(url: Discourse.store.store_upload(file, upload))

      upload.fix_dimensions!

      # Read the persisted columns: the thumbnail_* readers substitute the site
      # maxima when the column is NULL. tiny.svg is 115.2 x 86.4 px at 96 dpi,
      # which libvips <= 8.18 rounds to nearest and libvips >= 8.19 rounds up.
      persisted =
        upload.reload.attributes.slice("width", "height", "thumbnail_width", "thumbnail_height")

      expect(persisted["width"]).to be_within(1).of(115.2)
      expect(persisted["height"]).to be_within(1).of(86.4)
      expect(persisted["thumbnail_width"]).to be_within(1).of(115.2)
      expect(persisted["thumbnail_height"]).to be_within(1).of(86.4)
    end

    it "stores the detected dimensions for a zero-sized SVG" do
      upload = Fabricate(:upload, extension: "svg", width: nil, height: nil)
      file = file_from_fixtures("zero_sized.svg")
      upload.update!(url: Discourse.store.store_upload(file, upload))

      upload.fix_dimensions!

      expect([upload.reload.width, upload.height]).to eq([0, 0])
      expect([upload.thumbnail_width, upload.thumbnail_height]).to eq([0, 0])
    end

    it "stores zero dimensions when SVG dimension detection fails" do
      upload = Fabricate(:upload, extension: "svg", width: nil, height: nil)
      file = file_from_contents("invalid SVG", "invalid.svg")
      upload.update!(url: Discourse.store.store_upload(file, upload))

      upload.fix_dimensions!

      expect(
        upload.reload.attributes.slice("width", "height", "thumbnail_width", "thumbnail_height"),
      ).to eq("width" => 0, "height" => 0, "thumbnail_width" => 0, "thumbnail_height" => 0)
    end
  end

  it "dimension calculation returns nil on missing image" do
    SiteSetting.max_image_megapixels = 85
    upload = UploadCreator.new(huge_image, "image.png").create_for(user_id)
    upload.update_columns(width: nil, height: nil, thumbnail_width: nil, thumbnail_height: nil)

    missing_url = "wrong_folder#{upload.url}"
    upload.update_columns(url: missing_url)
    expect(upload.thumbnail_height).to eq(nil)
    expect(upload.thumbnail_width).to eq(nil)
  end

  it "extracts file extension" do
    created_upload = UploadCreator.new(image, image_filename).create_for(user_id)
    expect(created_upload.extension).to eq("png")
  end

  it "shortens original filenames while preserving the extension" do
    created_upload = Fabricate(:upload, original_filename: "#{"中" * 300}.png")

    expect(created_upload.reload.original_filename).to eq("#{"中" * 251}.png")
  end

  it "creates an invalid upload when the filename is blank" do
    SiteSetting.authorized_extensions = "*"
    created_upload = UploadCreator.new(attachment, nil).create_for(user_id)
    expect(created_upload.valid?).to eq(false)
  end

  describe ".extract_url" do
    let(:url) { "https://example.com/uploads/default/original/1X/d1c2d40ab994e8410c.png" }

    it "extracts the original upload path" do
      expect(Upload.extract_url(url).to_s).to eq("/original/1X/d1c2d40ab994e8410c.png")
    end
  end

  describe ".get_from_url" do
    let(:sha1) { "10f73034616a796dfd70177dc54b6def44c4ba6f" }
    let(:upload) { Fabricate(:upload, sha1: sha1) }

    it "works when the file has been uploaded" do
      expect(Upload.get_from_url(upload.url)).to eq(upload)
    end

    describe "for an extensionless url" do
      before do
        upload.update!(url: upload.url.sub(".png", ""))
        upload.reload
      end

      it "finds the upload by its extensionless URL" do
        expect(Upload.get_from_url(upload.url)).to eq(upload)
      end
    end

    it "finds an upload only when its full path matches" do
      upload.update!(url: "/uploads/default/12345/971308e535305c51.png")

      expect(Upload.get_from_url(upload.url)).to eq(upload)

      expect(Upload.get_from_url("/uploads/default/123131/971308e535305c51.png")).to eq(nil)
    end

    describe "for a url a tree" do
      before do
        upload.update!(
          url:
            Discourse.store.get_path_for("original", 16_001, upload.sha1, ".#{upload.extension}"),
        )
      end

      it "finds the upload by its nested directory URL" do
        expect(Upload.get_from_url(upload.url)).to eq(upload)
      end
    end

    it "works when using a cdn" do
      original_asset_host = Rails.configuration.action_controller.asset_host
      Rails.configuration.action_controller.asset_host = "http://my.cdn.com"

      expect(Upload.get_from_url(URI.join("http://my.cdn.com", upload.url).to_s)).to eq(upload)
    ensure
      Rails.configuration.action_controller.asset_host = original_asset_host
    end

    it "finds the upload by its full URL" do
      expect(
        Upload.get_from_url(URI.join("http://discourse.some.com:3000/", upload.url).to_s),
      ).to eq(upload)
    end

    it "doesn't blow up with an invalid URI" do
      expect { Upload.get_from_url("http://ip:port/index.html") }.not_to raise_error
      expect { Upload.get_from_url("mailto:admin%40example.com") }.not_to raise_error
      expect { Upload.get_from_url("mailto:example") }.not_to raise_error
    end

    describe "s3 store" do
      let(:upload) { Fabricate(:upload_s3) }
      let(:path) { upload.url.sub(SiteSetting.Upload.s3_base_url, "") }

      before { setup_s3 }

      it "can download an s3 upload" do
        stub_request(:get, upload.url).to_return(status: 200, body: "hello", headers: {})

        expect(upload.content).to eq("hello")
      end

      it "finds the S3 upload by its base URL" do
        upload
        expect(Upload.get_from_url(upload.url)).to eq(upload)
      end

      describe "when using a cdn" do
        let(:s3_cdn_url) { "https://mycdn.slowly.net" }

        before { SiteSetting.s3_cdn_url = s3_cdn_url }

        it "finds the matching upload" do
          upload
          expect(Upload.get_from_url(URI.join(s3_cdn_url, path).to_s)).to eq(upload)
        end

        describe "when upload bucket contains subfolder" do
          before { SiteSetting.s3_upload_bucket = "s3-upload-bucket/path/path2" }

          it "finds the matching upload" do
            upload
            expect(Upload.get_from_url(URI.join(s3_cdn_url, path).to_s)).to eq(upload)
          end
        end
      end

      it "finds the upload when S3 and assets share a CDN" do
        original_asset_host = Rails.configuration.action_controller.asset_host
        cdn_url = "http://my.cdn.com"
        Rails.configuration.action_controller.asset_host = cdn_url
        SiteSetting.s3_cdn_url = cdn_url
        upload

        expect(Upload.get_from_url(URI.join(cdn_url, path).to_s)).to eq(upload)
      ensure
        Rails.configuration.action_controller.asset_host = original_asset_host
      end
    end

    describe "when the filename in the URL is not the upload's sha1" do
      let(:path) { "/original/3X/d/d/#{"d" * 40}.png" }

      it "finds a local upload by its URL or its path within the store" do
        set_subfolder "/forum"
        upload.update!(url: "#{Discourse.store.relative_base_url}#{path}")

        expect(Upload.get_from_url("https://my.cdn.com#{upload.url}")).to eq(upload)
        expect(Upload.get_from_url(path)).to eq(upload)
      end

      it "finds a local upload stored under a previous database name by its CDN URL" do
        set_cdn_url "https://my.cdn.com/site"
        upload.update!(url: "/uploads/previous#{path}")

        expect(Upload.get_from_url(UrlHelper.absolute(upload.url))).to eq(upload)
      end

      it "does not find an upload whose URL only ends with the same path" do
        upload.update!(url: "/uploads/other#{path}")

        expect(Upload.get_from_url(path)).to eq(nil)
      end

      it "does not find an upload named in the fragment of another URL" do
        upload.update!(url: "//s3-upload-bucket.s3-us-west-1.amazonaws.com#{path}")
        other_path = "/original/3X/e/e/#{"e" * 40}.png"

        expect(Upload.get_from_url("#{other_path}#https:#{upload.url}")).to eq(nil)
      end

      it "finds an S3 upload in a bucket folder by its path within the folder" do
        setup_s3
        SiteSetting.s3_upload_bucket = "s3-upload-bucket/folder/"
        SiteSetting.s3_role_arn = "arn:aws:iam::123456789012:role/uploads"
        upload.update!(url: "#{Discourse.store.absolute_base_url}/folder#{path}")

        expect(Upload.get_from_url("https://my.cdn.com#{path}")).to eq(upload)
      end

      it "finds an S3 upload by the local URL it had before migration" do
        setup_s3
        store_path = "/#{Discourse.store.upload_path}#{path}"
        upload.update!(url: "#{Discourse.store.absolute_base_url}#{store_path}")

        expect(Upload.get_from_url("/forum#{store_path}")).to eq(upload)
      end

      it "finds an S3 upload stored in a previous bucket folder by its CDN or secure URL" do
        setup_s3
        SiteSetting.s3_cdn_url = "https://my.cdn.com/previous"
        upload.update!(url: "#{Discourse.store.absolute_base_url}/previous#{path}")

        expect(Upload.get_from_url(Discourse.store.cdn_url(upload.url))).to eq(upload)

        SiteSetting.s3_upload_bucket = "s3-upload-bucket/current"
        secure_url = Upload.secure_uploads_url_from_upload_url(upload.url)

        expect(Upload.get_from_url(secure_url)).to eq(upload)
        expect(Upload.get_from_url("/secure-media-uploads/previous#{path}")).to eq(upload)
        expect(Upload.get_from_url("/#{Upload.secure_uploads_store_path(secure_url)}")).to eq(
          upload,
        )
      end

      it "finds an S3 upload stored with a previous hostname" do
        setup_s3
        upload.update!(url: "//s3-upload-bucket.s3-us-west-1.amazonaws.com#{path}")

        expect(Upload.get_from_url("https:#{upload.url}?X-Amz-Expires=300")).to eq(upload)
      end
    end
  end

  describe ".get_from_urls" do
    let(:upload) { Fabricate(:upload, sha1: "10f73034616a796dfd70177dc54b6def44c4ba6f") }
    let(:upload2) { Fabricate(:upload, sha1: "2a7081e615f9075befd87a9a6d273935c0262cd5") }

    it "works with multiple uploads" do
      expect(Upload.get_from_urls([upload.url, upload2.url])).to contain_exactly(upload, upload2)
    end

    it "works for an extensionless URL" do
      url = upload.url.sub(".png", "")
      upload.update!(url: url)
      expect(Upload.get_from_urls([url])).to contain_exactly(upload)
    end

    it "works with uploads with mismatched URLs" do
      upload.update!(url: "/uploads/default/12345/971308e535305c51.png")
      expect(Upload.get_from_urls([upload.url])).to contain_exactly(upload)
      expect(Upload.get_from_urls(["/uploads/default/123131/971308e535305c51.png"])).to be_empty
    end

    it "works with an upload with a URL containing a deep tree" do
      upload.update!(
        url: Discourse.store.get_path_for("original", 16_001, upload.sha1, ".#{upload.extension}"),
      )
      expect(Upload.get_from_urls([upload.url])).to contain_exactly(upload)
    end

    it "works when using a CDN" do
      original_asset_host = Rails.configuration.action_controller.asset_host
      Rails.configuration.action_controller.asset_host = "http://my.cdn.com"

      expect(
        Upload.get_from_urls([URI.join("http://my.cdn.com", upload.url).to_s]),
      ).to contain_exactly(upload)
    ensure
      Rails.configuration.action_controller.asset_host = original_asset_host
    end

    it "works with full URLs" do
      expect(
        Upload.get_from_urls([URI.join("http://discourse.some.com:3000/", upload.url).to_s]),
      ).to contain_exactly(upload)
    end

    it "handles invalid URIs" do
      urls = %w[http://ip:port/index.html mailto:admin%40example.com mailto:example]
      expect { Upload.get_from_urls(urls) }.not_to raise_error
    end
  end

  describe ".generate_digest" do
    it "returns the upload's digest" do
      expect(Upload.generate_digest(image.path)).to eq("bc975735dfc6409c1c2aa5ebf2239949bcbdbd65")
    end
  end

  describe ".short_url" do
    it "generates the short URL" do
      upload = Upload.new(sha1: "bda2c513e1da04f7b4e99230851ea2aafeb8cc4e", extension: "png")
      expect(upload.short_url).to eq("upload://r3AYqESanERjladb4vBB7VsMBm6.png")

      upload.extension = nil
      expect(upload.short_url).to eq("upload://r3AYqESanERjladb4vBB7VsMBm6")
    end
  end

  describe ".sha1_from_short_url" do
    it "looks up the SHA1" do
      sha1 = "bda2c513e1da04f7b4e99230851ea2aafeb8cc4e"

      expect(Upload.sha1_from_short_url("upload://r3AYqESanERjladb4vBB7VsMBm6.png")).to eq(sha1)
      expect(Upload.sha1_from_short_url("upload://r3AYqESanERjladb4vBB7VsMBm6")).to eq(sha1)
      expect(Upload.sha1_from_short_url("r3AYqESanERjladb4vBB7VsMBm6")).to eq(sha1)
    end

    it "looks up the SHA1 with leading zeros" do
      sha1 = "0000c513e1da04f7b4e99230851ea2aafeb8cc4e"
      expect(Upload.sha1_from_short_url("upload://1Eg9p8rrCURq4T3a6iJUk0ri6.png")).to eq(sha1)
    end
  end

  describe ".sha1_from_long_url" do
    it "extracts the SHA1 from a regular upload URL" do
      expect(
        Upload.sha1_from_long_url(
          "https://cdn.test.com/test/original/4X/7/6/5/1b6453892473a467d07372d45eb05abc2031647a.png",
        ),
      ).to eq("1b6453892473a467d07372d45eb05abc2031647a")
    end

    it "extracts the SHA1 from a secure upload URL" do
      expect(
        Upload.sha1_from_long_url(
          "#{Discourse.base_url}\/secure-uploads/original/1X/1b6453892473a467d07372d45eb05abc2031647a.png",
        ),
      ).to eq("1b6453892473a467d07372d45eb05abc2031647a")
    end

    it "doesn't get a sha1 for a URL that does not match our scheme" do
      expect(
        Upload.sha1_from_long_url(
          "#{Discourse.base_url}\/blah/1b6453892473a467d07372d45eb05abc2031647a.png",
        ),
      ).to eq(nil)
    end
  end

  describe "#base62_sha1" do
    it "encodes the SHA1 in base 62" do
      upload.update!(sha1: "0000c513e1da04f7b4e99230851ea2aafeb8cc4e")
      expect(upload.base62_sha1).to eq("1Eg9p8rrCURq4T3a6iJUk0ri6")
    end
  end

  describe ".sha1_from_short_path" do
    it "looks up the SHA1 from a short path with or without an extension" do
      path = "/uploads/short-url/3UjQ4jHoyeoQndk5y3qHzm3QVTQ.png"
      sha1 = "1b6453892473a467d07372d45eb05abc2031647a"

      expect(Upload.sha1_from_short_path(path)).to eq(sha1)
      expect(Upload.sha1_from_short_path(path.sub(".png", ""))).to eq(sha1)
    end
  end

  describe "#to_s" do
    it "returns the upload URL" do
      expect(upload.to_s).to eq(upload.url)
    end
  end

  describe ".migrate_to_new_scheme" do
    it "does not migrate system uploads" do
      SiteSetting.migrate_to_new_scheme = true

      expect { Upload.migrate_to_new_scheme }.to_not change { Upload.pluck(:url) }
    end
  end

  describe ".update_secure_status" do
    it "respects the override parameter if provided" do
      upload.update!(secure: true)

      upload.update_secure_status(override: true)

      expect(upload.secure).to eq(true)

      upload.update_secure_status(override: false)

      expect(upload.secure).to eq(false)
    end

    it "marks a local upload as not secure with default settings" do
      upload.update!(secure: true)
      expect { upload.update_secure_status }.to change { upload.secure }

      expect(upload.secure).to eq(false)
    end

    context "with local attachment" do
      before { SiteSetting.authorized_extensions = "pdf" }

      let(:upload) do
        Fabricate(:upload, original_filename: "small.pdf", extension: "pdf", secure: true)
      end

      it "marks a local attachment as secure if secure uploads enabled" do
        upload.update!(secure: false, access_control_post: Fabricate(:private_message_post))
        enable_secure_uploads

        expect { upload.update_secure_status }.to change { upload.secure }

        expect(upload.secure).to eq(true)
      end

      it "marks a local attachment as not secure if secure uploads enabled" do
        expect { upload.update_secure_status }.to change { upload.secure }

        expect(upload.secure).to eq(false)
      end
    end

    it "does not change secure status of a non-attachment when prevent_anons_from_downloading_files is enabled by itself" do
      SiteSetting.prevent_anons_from_downloading_files = true
      SiteSetting.authorized_extensions = "mp4"
      upload.update!(original_filename: "small.mp4", extension: "mp4")

      expect { upload.update_secure_status }.not_to change { upload.secure }

      expect(upload.secure).to eq(false)
    end

    context "with secure uploads enabled" do
      before { enable_secure_uploads }

      it "does not mark an image upload as not secure when there is no access control post id, to avoid unintentional exposure" do
        upload.update!(secure: true)
        upload.update_secure_status
        expect(upload.secure).to eq(true)
      end

      it "marks the upload as not secure if its access control post is a public post" do
        FileStore::S3Store.any_instance.expects(:update_upload_access_control).with(upload)
        upload.update!(secure: true, access_control_post: Fabricate(:post))
        upload.update_secure_status
        expect(upload.secure).to eq(false)
      end

      it "leaves the upload as secure if its access control post is a PM post" do
        upload.update!(secure: true, access_control_post: Fabricate(:private_message_post))
        upload.update_secure_status
        expect(upload.secure).to eq(true)
      end

      it "does not attempt to change the ACL if the secure status has not changed" do
        FileStore::S3Store.any_instance.expects(:update_upload_access_control).with(upload).never
        upload.update!(secure: true, access_control_post: Fabricate(:private_message_post))
        upload.update_secure_status
      end

      it "marks an image upload as secure if login_required is enabled" do
        SiteSetting.login_required = true
        upload.update!(secure: false)

        expect { upload.update_secure_status }.to change { upload.secure }

        expect(upload.reload.secure).to eq(true)
      end

      it "does not mark an upload used for a custom emoji as secure" do
        SiteSetting.login_required = true
        upload.update!(secure: false)
        CustomEmoji.create(name: "meme", upload: upload)
        upload.update_secure_status
        expect(upload.reload.secure).to eq(false)
      end

      it "does not mark an upload whose origin matches a regular emoji as secure (sometimes emojis are downloaded in pull_hotlinked_images)" do
        SiteSetting.login_required = true
        falafel =
          Emoji.all.find do |e|
            e.url == "/images/emoji/twitter/falafel.png?v=#{Emoji::EMOJI_VERSION}"
          end
        upload.update!(secure: false, origin: "http://localhost:3000#{falafel.url}")
        upload.update_secure_status
        expect(upload.reload.secure).to eq(false)
      end

      it "does not mark any upload with origin containing images/emoji in the URL" do
        SiteSetting.login_required = true
        upload.update!(secure: false, origin: "http://localhost:3000/images/emoji/test.png")
        upload.update_secure_status
        expect(upload.reload.secure).to eq(false)
      end

      it "does not throw an error if the object storage provider does not support ACLs" do
        FileStore::S3Store
          .any_instance
          .stubs(:update_upload_access_control)
          .raises(
            Aws::S3::Errors::NotImplemented.new(
              "A header you provided implies functionality that is not implemented",
              "",
            ),
          )
        upload.update!(secure: true, access_control_post: Fabricate(:private_message_post))
        expect { upload.update_secure_status }.not_to raise_error
      end

      it "succeeds even if the extension of the upload is not authorized" do
        upload.update!(secure: false, access_control_post: Fabricate(:private_message_post))
        SiteSetting.login_required = true
        SiteSetting.authorized_extensions = ""
        upload.update_secure_status
        upload.reload
        expect(upload.secure).to eq(true)
      end

      it "respects the authorized extensions when creating a new upload, no matter its secure status" do
        SiteSetting.login_required = true
        SiteSetting.authorized_extensions = ""
        expect do
          Fabricate(
            :upload,
            access_control_post: Fabricate(:private_message_post),
            security_last_changed_at: Time.zone.now,
            security_last_changed_reason: "test",
            secure: true,
          )
        end.to raise_error(ActiveRecord::RecordInvalid)
      end

      context "when secure_uploads_pm_only is true" do
        before { SiteSetting.secure_uploads_pm_only = true }

        it "does not mark an image upload as secure if login_required is enabled" do
          SiteSetting.login_required = true
          upload.update!(secure: false)
          expect { upload.update_secure_status }.not_to change { upload.secure }
          expect(upload.reload.secure).to eq(false)
        end

        it "marks the upload as not secure if its access control post is a public post" do
          upload.update!(secure: true, access_control_post: Fabricate(:post))
          upload.update_secure_status
          expect(upload.secure).to eq(false)
        end

        it "leaves the upload as secure if its access control post is a PM post" do
          upload.update!(secure: true, access_control_post: Fabricate(:private_message_post))
          upload.update_secure_status
          expect(upload.secure).to eq(true)
        end
      end
    end

    context "with optimized videos" do
      before do
        extensions = SiteSetting.authorized_extensions.split("|")
        SiteSetting.authorized_extensions = (extensions | %w[mp4 mov avi mkv]).join("|")
        enable_secure_uploads
      end

      it "syncs optimized video secure status when original upload secure status changes from false to true" do
        original_upload = Fabricate(:upload, secure: false)
        optimized_video = Fabricate(:optimized_video, upload: original_upload)
        optimized_upload = optimized_video.optimized_upload
        optimized_upload.update!(secure: false)

        FileStore::S3Store.any_instance.expects(:update_upload_access_control).with(original_upload)
        FileStore::S3Store
          .any_instance
          .expects(:update_upload_access_control)
          .with(optimized_upload)

        original_upload.update!(access_control_post: Fabricate(:private_message_post))
        original_upload.update_secure_status

        expect(original_upload.reload.secure).to eq(true)
        expect(optimized_upload.reload.secure).to eq(true)
      end

      it "syncs optimized video secure status when original upload secure status changes from true to false" do
        original_upload =
          Fabricate(:upload, secure: true, access_control_post: Fabricate(:private_message_post))
        optimized_video = Fabricate(:optimized_video, upload: original_upload)
        optimized_upload = optimized_video.optimized_upload
        optimized_upload.update!(secure: true)

        FileStore::S3Store.any_instance.expects(:update_upload_access_control).with(original_upload)
        FileStore::S3Store
          .any_instance
          .expects(:update_upload_access_control)
          .with(optimized_upload)

        original_upload.update!(access_control_post: Fabricate(:post))
        original_upload.update_secure_status

        expect(original_upload.reload.secure).to eq(false)
        expect(optimized_upload.reload.secure).to eq(false)
      end

      it "does not update optimized video secure status if it already matches" do
        original_upload =
          Fabricate(:upload, secure: true, access_control_post: Fabricate(:private_message_post))
        optimized_video = Fabricate(:optimized_video, upload: original_upload)
        optimized_upload = optimized_video.optimized_upload
        optimized_upload.update!(secure: true)

        FileStore::S3Store
          .any_instance
          .expects(:update_upload_access_control)
          .with(original_upload)
          .never

        original_upload.update_secure_status

        expect(original_upload.reload.secure).to eq(true)
        expect(optimized_upload.reload.secure).to eq(true)
      end

      it "syncs multiple optimized videos when original upload secure status changes" do
        original_upload = Fabricate(:upload, secure: false)
        optimized_video1 =
          Fabricate(:optimized_video, upload: original_upload, adapter: "aws_mediaconvert")
        optimized_video2 =
          Fabricate(:optimized_video, upload: original_upload, adapter: "other_adapter")
        optimized_upload1 = optimized_video1.optimized_upload
        optimized_upload2 = optimized_video2.optimized_upload
        optimized_upload1.update!(secure: false)
        optimized_upload2.update!(secure: false)

        FileStore::S3Store.any_instance.expects(:update_upload_access_control).with(original_upload)
        FileStore::S3Store
          .any_instance
          .expects(:update_upload_access_control)
          .with(optimized_upload1)
        FileStore::S3Store
          .any_instance
          .expects(:update_upload_access_control)
          .with(optimized_upload2)

        original_upload.update!(access_control_post: Fabricate(:private_message_post))
        original_upload.update_secure_status

        expect(original_upload.reload.secure).to eq(true)
        expect(optimized_upload1.reload.secure).to eq(true)
        expect(optimized_upload2.reload.secure).to eq(true)
      end
    end
  end

  describe ".extract_upload_ids" do
    let(:upload) { Fabricate(:upload) }

    it "works with short URLs" do
      ids = Upload.extract_upload_ids("This URL #{upload.short_url} is an upload")
      expect(ids).to contain_exactly(upload.id)
    end

    it "works with SHA1s" do
      ids = Upload.extract_upload_ids("This URL /#{upload.sha1} is an upload")
      expect(ids).to contain_exactly(upload.id)
    end

    it "works with Base62 hashes" do
      ids = Upload.extract_upload_ids("This URL /#{Upload.base62_sha1(upload.sha1)} is an upload")
      expect(ids).to contain_exactly(upload.id)
    end

    it "works with shorter base62 hashes (when sha1 has leading 0s)" do
      upload.update(sha1: "0000c513e1da04f7b4e99230851ea2aafeb8cc4e")
      base62 = Upload.base62_sha1(upload.sha1).delete_prefix("0")
      ids = Upload.extract_upload_ids("This URL /#{base62} is an upload")
      expect(ids).to contain_exactly(upload.id)
    end
  end

  describe ".sha1_from_base62_encoded" do
    it "rejects base62 strings that are too long" do
      long_base62 = "A" * 1000
      expect(Upload.sha1_from_base62_encoded(long_base62)).to be_nil
    end
  end

  def enable_secure_uploads
    setup_s3
    SiteSetting.secure_uploads = true
    stub_upload(upload)
  end

  describe ".destroy" do
    it "can correctly clear information when destroying an upload" do
      upload = Fabricate(:upload)
      user = Fabricate(:user)

      user.user_profile.update!(
        card_background_upload_id: upload.id,
        profile_background_upload_id: upload.id,
      )

      upload.destroy

      user.user_profile.reload

      expect(user.user_profile.card_background_upload_id).to eq(nil)
      expect(user.user_profile.profile_background_upload_id).to eq(nil)
    end

    it "removes the video thumbnail links of a destroyed video or thumbnail" do
      Fabricate(:video_thumbnail).upload.destroy!
      Fabricate(:video_thumbnail).thumbnail_upload.destroy!

      expect(VideoThumbnail.count).to eq(0)
    end
  end

  describe ".secure_uploads_url_from_upload_url" do
    before do
      # must be done so signed_url_for_path exists
      enable_secure_uploads
    end

    it "gets the secure uploads url from an S3 upload url" do
      upload = Fabricate(:upload_s3, secure: true)
      url = upload.url
      secure_url = Upload.secure_uploads_url_from_upload_url(url)
      expect(secure_url).not_to include(SiteSetting.Upload.absolute_base_url)
    end
  end

  describe ".secure_uploads_url?" do
    it "recognizes authority-free paths and matching origins only" do
      secure_path = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      base_uri = URI.parse(Discourse.base_url)
      local_url = "#{base_uri.scheme}://#{base_uri.host.upcase}:#{base_uri.port}#{secure_path}"

      expect(Upload.secure_uploads_url?(local_url)).to eq(true)
      expect(Upload.secure_uploads_url?(secure_path)).to eq(true)

      foreign_urls = [
        "https://attacker.invalid#{secure_path}",
        "//attacker.invalid#{secure_path}",
        "#{base_uri.scheme == "https" ? "http" : "https"}://#{base_uri.host}:#{base_uri.port}#{secure_path}",
        "#{base_uri.scheme}://ignored@#{base_uri.host}:#{base_uri.port}#{secure_path}",
      ]
      expect(foreign_urls).to all(satisfy { |url| !Upload.secure_uploads_url?(url) })
    end

    it "recognizes a first-party scheme-relative secure url emitted by cook_url" do
      setup_s3
      SiteSetting.secure_uploads = true
      upload = Fabricate(:upload_s3, secure: true)

      cooked_url = UrlHelper.cook_url(upload.url, secure: true)

      expect(cooked_url).to start_with("//")
      expect(Upload.secure_uploads_url?(cooked_url)).to eq(true)
    end

    it "resolves an omitted port from the scheme instead of a custom site port" do
      secure_path = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      Discourse.stubs(:base_url).returns("https://forum.example:8443")
      Discourse.stubs(:asset_host).returns(nil)
      Discourse.stubs(:base_protocol).returns("https")

      expect(Upload.secure_uploads_url?("//forum.example:8443#{secure_path}")).to eq(true)
      expect(Upload.secure_uploads_url?("https://forum.example:8443#{secure_path}")).to eq(true)

      # an omitted port resolves to the scheme default (443), not the site's custom port
      expect(Upload.secure_uploads_url?("//forum.example#{secure_path}")).to eq(false)
      expect(Upload.secure_uploads_url?("//forum.example:443#{secure_path}")).to eq(false)
      expect(Upload.secure_uploads_url?("https://forum.example#{secure_path}")).to eq(false)
    end

    it "does not get false positives on a topic url" do
      url = "/t/secure-uploads-are-cool/42839"
      expect(Upload.secure_uploads_url?(url)).to eq(false)
    end

    it "returns true only for secure uploads URL for actual media (images/video/audio)" do
      url = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.mp4"
      expect(Upload.secure_uploads_url?(url)).to eq(true)
      url = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      expect(Upload.secure_uploads_url?(url)).to eq(true)
      url = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.mp3"
      expect(Upload.secure_uploads_url?(url)).to eq(true)
      url = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.pdf"
      expect(Upload.secure_uploads_url?(url)).to eq(false)
    end

    it "does not work for regular upload urls" do
      url = "/uploads/default/test_0/original/1X/e1864389d8252958586c76d747b069e9f68827e3.png"
      expect(Upload.secure_uploads_url?(url)).to eq(false)
    end

    it "does not raise for invalid URLs" do
      url = "http://URL:%20https://google.com"
      expect(Upload.secure_uploads_url?(url)).to eq(false)
    end
  end

  describe ".signed_url_from_secure_uploads_url" do
    it "signs only authority-free paths and matching origins" do
      secure_path = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      signed_url = "https://s3.example.com/signed-upload.png"
      store = stub
      store.stubs(:signed_url_for_path).returns(signed_url)
      Discourse.stubs(:store).returns(store)

      expect(
        Upload.signed_url_from_secure_uploads_url(secure_path, include_content_disposition: false),
      ).to eq(signed_url)

      base_uri = URI.parse(Discourse.base_url)
      foreign_urls = [
        "https://attacker.invalid#{secure_path}",
        "//attacker.invalid#{secure_path}",
        "#{base_uri.scheme == "https" ? "http" : "https"}://#{base_uri.host}:#{base_uri.port}#{secure_path}",
        "#{base_uri.scheme}://ignored@#{base_uri.host}:#{base_uri.port}#{secure_path}",
      ]
      expect(
        foreign_urls.map do |url|
          Upload.signed_url_from_secure_uploads_url(url, include_content_disposition: false)
        end,
      ).to eq(foreign_urls)
    end

    it "does not sign scheme-relative urls that omit a custom site port" do
      secure_path = "/secure-uploads/original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      signed_url = "https://s3.example.com/signed-upload.png"
      store = stub
      store.stubs(:signed_url_for_path).returns(signed_url)
      Discourse.stubs(:store).returns(store)
      Discourse.stubs(:base_url).returns("https://forum.example:8443")
      Discourse.stubs(:asset_host).returns(nil)
      Discourse.stubs(:base_protocol).returns("https")

      expect(
        Upload.signed_url_from_secure_uploads_url(
          "//forum.example:8443#{secure_path}",
          include_content_disposition: false,
        ),
      ).to eq(signed_url)

      omitted_port_url = "//forum.example#{secure_path}"
      expect(
        Upload.signed_url_from_secure_uploads_url(
          omitted_port_url,
          include_content_disposition: false,
        ),
      ).to eq(omitted_port_url)
    end
  end

  describe ".secure_uploads_store_path" do
    it "returns the path the route resolves to, whatever else the URL names" do
      store_path = "original/2X/f/f62055931bb702c7fd8f552fb901f977e0289a18.png"
      other_key = "/original/2X/a/a94a8fe5ccb19ba61c4c0873d391e987982fbbd3.png"
      urls = [
        "/secure-uploads/#{store_path}",
        "#{Discourse.base_url}/secure-uploads/#{store_path}",
        "/secure-uploads/#{store_path.sub("original/", "original//")}?x=#{other_key}",
        "/secure-uploads/#{store_path.sub("original/", "original%2F")}?x=#{other_key}",
        "/secure-uploads/#{store_path.sub("original/", "original//")}##{other_key}",
      ]

      expect(urls.map { |url| Upload.secure_uploads_store_path(url) }).to all(eq(store_path))
    end
  end

  describe "#dominant_color" do
    let(:white_image) { Fabricate(:image_upload, color: "white") }
    let(:red_image) { Fabricate(:image_upload, color: "red") }
    let(:high_color_image) do
      upload = Fabricate(:upload)
      file = file_from_fixtures("dominant-color-low-alpha-16bit.png")
      upload.update!(url: Discourse.store.store_upload(file, upload))
      upload
    end
    let(:tiny_image) do
      upload = Fabricate(:upload, extension: "png")
      file = file_from_fixtures("cropped.png")
      upload.update!(url: Discourse.store.store_upload(file, upload))
      upload
    end
    let(:ico_image) do
      upload = Fabricate(:upload, extension: "ico")
      file = file_from_fixtures("smallest.ico")
      upload.update!(url: Discourse.store.store_upload(file, upload))
      upload
    end
    let(:not_an_image) do
      upload = Fabricate(:upload)

      file = Tempfile.new(%w[invalid .txt])
      file << "Not really an image"
      file.rewind

      upload.update(url: Discourse.store.store_upload(file, upload), extension: "txt")
      upload
    end
    let(:invalid_image) do
      upload = Fabricate(:upload)

      file = Tempfile.new(%w[invalid .png])
      file << "Not really an image"
      file.rewind

      upload.update(url: Discourse.store.store_upload(file, upload))
      upload
    end

    it "calculates the dominant color" do
      expect(tiny_image.dominant_color(calculate_if_missing: true)).to eq("565342")
    end

    it "normalizes a 16-bit dominant color" do
      color = high_color_image.dominant_color(calculate_if_missing: true)

      expect(color).to eq("FF0000")
      expect(high_color_image.dominant_color).to eq(color)
    end

    it "stores an empty dominant color for ICO images" do
      expect(ico_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(ico_image.dominant_color).to eq("")
    end

    it "stores an empty dominant color after image processing fails" do
      DiscourseVips.stubs(:dominant_color).raises(DiscourseVips::Error).then.returns("FFFFFF")

      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
    end

    it "can be backfilled" do
      expect(white_image.dominant_color).to eq(nil)
      expect(red_image.dominant_color).to eq(nil)

      Upload.backfill_dominant_colors!(5)

      white_image.reload
      red_image.reload

      expect(white_image.dominant_color).to eq("FFFFFF")
      expect(red_image.dominant_color).to eq("FF0000")
    end

    it "is backfilled by the job" do
      expect(white_image.dominant_color).to eq(nil)
      expect(red_image.dominant_color).to eq(nil)

      Jobs::BackfillDominantColors.new.execute({})

      white_image.reload
      red_image.reload

      expect(white_image.dominant_color).to eq("FFFFFF")
      expect(red_image.dominant_color).to eq("FF0000")
    end

    it "stores an empty string for non-image uploads" do
      expect(not_an_image.dominant_color).to eq(nil)
      expect(not_an_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(not_an_image.dominant_color).to eq("")
    end

    it "stores an empty string when the file is missing from the store" do
      File.delete(Discourse.store.path_for(white_image))

      expect(white_image.dominant_color).to eq(nil)
      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(white_image.dominant_color).to eq("")
    end

    it "correctly handles invalid image files" do
      expect(invalid_image.dominant_color).to eq(nil)
      expect(invalid_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(invalid_image.dominant_color).to eq("")
    end

    it "stores an empty string for an invalid dominant color response" do
      DiscourseVips.stubs(:dominant_color).returns("invalid")

      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(white_image.dominant_color).to eq("")
    end

    it "correctly handles error when file is too large to download" do
      white_image.stubs(:local?).returns(false)
      FileHelper.stubs(:download).returns(nil)

      expect(white_image.dominant_color).to eq(nil)
      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(white_image.dominant_color).to eq("")
    end

    it "correctly handles error when file has HTTP error" do
      white_image.stubs(:local?).returns(false)
      FileHelper.stubs(:download).raises(FinalDestination::HTTPError.new("Error"))

      expect(white_image.dominant_color).to eq(nil)
      expect(white_image.dominant_color(calculate_if_missing: true)).to eq("")
      expect(white_image.dominant_color).to eq("")
    end

    it "is validated for length" do
      u = Fabricate(:upload)

      # Acceptable values
      u.update!(dominant_color: nil)
      u.update!(dominant_color: "")
      u.update!(dominant_color: "abcdef")

      expect { u.update!(dominant_color: "toomanycharacters") }.to raise_error(
        ActiveRecord::RecordInvalid,
      )

      expect { u.update!(dominant_color: "abcd") }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end

  describe ".mark_invalid_s3_uploads_as_missing" do
    it "changes invalid_etag verification statuses to s3_file_missing" do
      upload_1 =
        Fabricate(:upload_s3, verification_status: Upload.verification_statuses[:invalid_etag])

      upload_2 =
        Fabricate(:upload_s3, verification_status: Upload.verification_statuses[:invalid_etag])

      upload_3 = Fabricate(:upload_s3, verification_status: Upload.verification_statuses[:verified])

      Upload.mark_invalid_s3_uploads_as_missing

      expect(upload_1.reload.verification_status).to eq(
        Upload.verification_statuses[:s3_file_missing_confirmed],
      )

      expect(upload_2.reload.verification_status).to eq(
        Upload.verification_statuses[:s3_file_missing_confirmed],
      )

      expect(upload_3.reload.verification_status).to eq(Upload.verification_statuses[:verified])
    end
  end
end
