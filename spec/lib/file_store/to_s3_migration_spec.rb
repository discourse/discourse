# frozen_string_literal: true

RSpec.describe FileStore::ToS3Migration do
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

require "file_store/to_s3_migration"

RSpec.describe FileStore::ToS3Migration do
  describe "#migrate" do
    it "remaps relative and absolute form URLs, including omitted answers, in one pass" do
      GlobalSetting.stubs(:cdn_url).returns("https://old-cdn.example.com")
      db = RailsMultisite::ConnectionManagement.current_db
      path = "/uploads/#{db}/original/1X/#{"a" * 40}.png"
      template =
        Fabricate(
          :form_template,
          template: [
            { id: "image", type: "composer" },
            { id: "hidden", type: "composer" },
          ].as_json.to_yaml,
          output_template: "{{ answers.image }}",
        )
      submission =
        FormTemplate::Submission.from_template(
          template,
          answers: {
            "image" => "![](#{Discourse.base_url}#{path})",
            "hidden" => "![](#{path})",
          },
        )
      post = Fabricate(:post, raw: submission.normalized_raw, form_data: submission.to_h)
      Upload.by_users.delete_all
      setup_s3
      # File transfer is outside this regression; exercise the real URL migration
      # with an empty local inventory and the SDK's stubbed S3 responses.
      IO
        .stubs(:popen)
        .with("cd #{Rails.public_path} && find uploads/#{db}/original -type f")
        .returns(StringIO.new(""))
      migration =
        described_class.new(
          s3_options: {
            bucket: SiteSetting.s3_upload_bucket,
            client_options: {
              stub_responses: true,
              region: "us-west-1",
            },
          },
          migrate_to_multisite: true,
        )

      migration.migrate

      expected = "![](#{SiteSetting.Upload.s3_base_url}#{path})"
      expect(post.reload.form_submission.answers.values).to eq([expected, expected])
      expect(post.raw).to eq(expected)
      edited =
        post.form_submission.with_answers(post.form_submission.answers.merge("hidden" => "Updated"))
      expect(post.update(raw: edited.normalized_raw, form_data: edited.to_h)).to eq(true)
      expect(post.reload.raw).to eq(expected)
    end
  end
end
