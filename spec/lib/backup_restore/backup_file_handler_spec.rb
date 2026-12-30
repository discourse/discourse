# frozen_string_literal: true

require_relative "shared_context_for_backup_restore"

RSpec.describe BackupRestore::BackupFileHandler do
  include_context "with shared backup restore context"

  describe ".download" do
    it "downloads from an allowlisted internal host on a nonstandard port" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("backup.internal")
      url = "https://backup.internal:8443/backups/backup.tar.gz"
      stub_request(:get, url).to_return(status: 200, body: "backup")

      tmpfile = described_class.download(url)

      expect(tmpfile.read).to eq("backup")
    ensure
      tmpfile&.close
      tmpfile&.unlink
    end

    it "downloads from a protocol relative URL" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("backup.internal")
      url = "//backup.internal:8443/backups/backup.tar.gz"
      stub_request(:get, "https:#{url}").to_return(status: 200, body: "backup")

      tmpfile = described_class.download(url)

      expect(tmpfile.read).to eq("backup")
    ensure
      tmpfile&.close
      tmpfile&.unlink
    end

    it "rejects redirects to an unapproved port on another origin" do
      GlobalSetting.stubs(:allowed_internal_hosts).returns("backup.internal")
      from = "https://backup.internal:8443/backups/backup.tar.gz"
      to = "http://backup.internal:9200/admin"
      stub_request(:get, from).to_return(status: 302, headers: { "Location" => to })
      stub_request(:get, to).to_return(status: 200, body: "secret")

      expect { described_class.download(from) }.to raise_error(
        RuntimeError,
        "Failed to download the backup archive.",
      )
      expect(WebMock).to have_requested(:get, from).once
      expect(WebMock).not_to have_requested(:get, to)
    end
  end

  it "works with current backup file format" do
    expect_decompress_and_clean_up_to_work(
      backup_filename: "backup_since_v1.6.tar.gz",
      require_metadata_file: false,
      require_uploads: true,
    )
  end

  it "raises when the archive download fails" do
    FileHelper.stubs(:download).returns(nil)

    expect { described_class.download("https://example.com/backups/backup.tar.gz") }.to raise_error(
      RuntimeError,
      "Failed to download the backup archive.",
    )
  end

  it "works with URLs" do
    expect_decompress_and_clean_up_to_work(
      backup_filename: "backup_since_v1.6.tar.gz",
      url: "https://example.com/backups/backup_since_v1.6.tar.gz?",
      require_metadata_file: false,
      require_uploads: true,
    )
  end

  it "works with SQL only backup file" do
    expect_decompress_and_clean_up_to_work(
      backup_filename: "sql_only_backup.sql.gz",
      expected_dump_filename: "sql_only_backup.sql",
      require_metadata_file: false,
      require_uploads: false,
    )
  end

  it "works with backup file which uses wrong upload path" do
    expect_decompress_and_clean_up_to_work(
      backup_filename: "backup_with_wrong_upload_path.tar.gz",
      require_metadata_file: false,
      require_uploads: true,
      expected_upload_paths: %w[
        uploads/default/original/1X/both.txt
        uploads/default/original/1X/only-uploads.txt
        uploads/default/original/1X/only-var.txt
      ],
    ) do |upload_path|
      content = File.read(upload_path).chomp

      case File.basename(upload_path)
      when "both.txt", "only-var.txt"
        expect(content).to eq("var")
      when "only-uploads.txt"
        expect(content).to eq("uploads")
      end
    end
  end

  it "allows overriding the backup store" do
    SiteSetting.s3_backup_bucket = "s3-backup-bucket"
    SiteSetting.s3_access_key_id = "s3-access-key-id"
    SiteSetting.s3_secret_access_key = "s3-secret-access-key"
    SiteSetting.backup_location = BackupLocationSiteSetting::S3

    expect_decompress_and_clean_up_to_work(
      backup_filename: "backup_since_v1.6.tar.gz",
      require_metadata_file: false,
      require_uploads: true,
      location: BackupLocationSiteSetting::LOCAL,
    )
  end

  it "rejects archives with unsupported file types" do
    archive = File.join(BackupRestore::LocalBackupStore.base_directory, "symlinks.tar.gz")
    FileUtils.mkdir_p(File.dirname(archive))

    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "dump.sql"), "SELECT 1;")
      File.symlink("dump.sql", File.join(dir, "link"))
      Discourse::Utils.execute_command("tar", "-czf", archive, "-C", dir, ".")
    end

    Dir.mktmpdir do |root|
      handler = described_class.new(logger, "symlinks.tar.gz", "default", root_tmp_directory: root)
      expect { handler.decompress }.to raise_error(/unsupported file types/)
    end
  ensure
    FileUtils.rm_f(archive)
  end
end
