# frozen_string_literal: true

RSpec.describe FileStore::ToS3Migration do
  describe "#migration_successful?" do
    before { setup_s3 }

    def unmigrated_uploads_report
      migration = described_class.new(s3_options: { bucket: SiteSetting.s3_upload_bucket })
      capture_stdout { migration.migration_successful? }[/\d+ of \d+ uploads are not migrated/]
    end

    it "does not expect an upload that never had a file to have moved" do
      Fabricate(:upload, url: "/uploads/default/original/1X/#{"a" * 40}.png")

      expect { Fabricate(:upload, url: "") }.not_to change { unmigrated_uploads_report }
      expect(unmigrated_uploads_report).to be_present
    end
  end

  describe "#migrate" do
    let(:root) { Dir.mktmpdir }
    let(:public_dir) { File.join(root, "public") }
    let(:upload_dir) { File.join(public_dir, "uploads", "default", "original", "1X") }
    let(:fake_s3) { FakeS3.create }

    before do
      setup_s3
      Rails.stubs(:public_path).returns(Pathname.new(public_dir))
      described_class.any_instance.stubs(:uploads_migrated_to_new_scheme?).returns(true)
      described_class.any_instance.stubs(:migration_successful?).returns(true)
      s3_client = fake_s3.s3_client
      Aws::S3::Client.stubs(:new).returns(s3_client)
    end

    after { FileUtils.rm_rf(root) }

    def migrate
      silence_stdout do
        described_class.new(s3_options: { bucket: SiteSetting.s3_upload_bucket }).migrate
      end
    end

    it "does not split file names on newlines" do
      FileUtils.mkdir_p(upload_dir)
      File.write(File.join(upload_dir, "a\nb.png"), "b")

      migrate

      expect(
        fake_s3.bucket(SiteSetting.s3_upload_bucket).find_object("original/1X/a\nb.png"),
      ).to be_present
    end

    it "rewrites inline images of known uploads to short urls" do
      upload = Fabricate(:upload)
      unknown = "![](/uploads/default/original/1X/#{"f" * 40}.png)"
      post = Fabricate(:post)
      post.update_columns(raw: "![](/uploads/default/original/1X/#{upload.sha1}.png) #{unknown}")

      migrate

      expect(post.reload.raw).to eq("![](#{upload.short_url}) #{unknown}")
    end
  end
end
