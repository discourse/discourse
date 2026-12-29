# frozen_string_literal: true

RSpec.describe BackupRestore::UrlImporter do
  subject(:importer) { described_class.new(url) }

  before { SiteSetting.backup_location = BackupLocationSiteSetting::LOCAL }

  describe "filename parsing" do
    context "with a regular https url" do
      let(:url) { "https://example.com/backups/backup.tar.gz" }

      it "extracts the filename" do
        expect(importer.filename).to eq("backup.tar.gz")
      end
    end

    context "with a url that has query params" do
      let(:url) { "https://s3.example.com/backups/backup.tar.gz?X-Amz-Signature=abc123" }

      it "strips the query params from the filename" do
        expect(importer.filename).to eq("backup.tar.gz")
      end
    end

    context "with a .gz filename" do
      let(:url) { "https://example.com/backup.gz" }

      it "is valid" do
        expect(importer.filename).to eq("backup.gz")
      end
    end

    context "with a non-http url" do
      let(:url) { "ftp://example.com/backup.tar.gz" }

      it "raises InvalidUrl" do
        expect { importer }.to raise_error(BackupRestore::UrlImporter::InvalidUrl)
      end
    end

    context "with a malformed url" do
      let(:url) { "not a url" }

      it "raises InvalidUrl" do
        expect { importer }.to raise_error(BackupRestore::UrlImporter::InvalidUrl)
      end
    end

    context "with a url without a host" do
      let(:url) { "https:///backup.tar.gz" }

      it "raises InvalidUrl" do
        expect { importer }.to raise_error(BackupRestore::UrlImporter::InvalidUrl)
      end
    end

    context "with an invalid extension" do
      let(:url) { "https://example.com/backup.zip" }

      it "raises InvalidFilename" do
        expect { importer }.to raise_error(BackupRestore::UrlImporter::InvalidFilename)
      end
    end

    context "with a filename containing invalid characters" do
      let(:url) { "https://example.com/my%20backup.tar.gz" }

      it "raises InvalidFilename" do
        expect { importer }.to raise_error(BackupRestore::UrlImporter::InvalidFilename)
      end
    end
  end

  describe "#import" do
    let(:url) { "https://example.com/backups/backup.tar.gz" }

    around do |ex|
      Dir.mktmpdir do |dir|
        @base_directory = dir
        ex.run
      end
    end

    before do
      allow(BackupRestore::LocalBackupStore).to receive(:base_directory).and_return(@base_directory)
      allow(DiskSpace).to receive(:free).and_return(100.gigabytes)
    end

    let(:stored_path) { File.join(@base_directory, "backup.tar.gz") }

    def stub_download
      stub_request(:get, url).to_return(body: "test backup")
      allow(BackupRestore::BackupFileHandler).to receive(:download).and_call_original
    end

    it "downloads the file into the local store" do
      stub_download

      expect { importer.import }.to change {
        BackupRestore::BackupStore.create.files.map(&:filename)
      }.from([]).to(["backup.tar.gz"])

      expect(File.read(stored_path)).to eq("test backup")
    end

    it "uses the local backup volume for staging and the size limit with validation enabled" do
      stub_download
      allow(DiskSpace).to receive(:free).with(@base_directory).and_return(10.gigabytes)

      importer.import

      expect(BackupRestore::BackupFileHandler).to have_received(:download) do |source, **options|
        expect(source).to eq(url)
        expect(options[:validate_uri]).to eq(true)
        expect(options[:max_file_size]).to eq(9.gigabytes)
        expect(File.dirname(options[:tmp_dir])).to eq(@base_directory)
      end
      expect(Dir.children(@base_directory)).to eq(["backup.tar.gz"])
    end

    it "skips uri validation when validate_uri is false" do
      stub_download

      described_class.new(url, validate_uri: false).import

      expect(BackupRestore::BackupFileHandler).to have_received(:download) do |_source, **options|
        expect(options[:validate_uri]).to eq(false)
      end
    end

    it "raises StorageError when there is not enough space in the local backup directory" do
      allow(DiskSpace).to receive(:free).with(@base_directory).and_return(
        BackupRestore::UrlImporter::DOWNLOAD_SPACE_RESERVE,
      )

      expect { importer.import }.to raise_error(BackupRestore::BackupStore::StorageError)
    end

    it "raises BackupFileExists when the file is already in the store" do
      stub_download
      FileUtils.touch(stored_path)

      expect { importer.import }.to raise_error(BackupRestore::BackupStore::BackupFileExists)
      expect(File.read(stored_path)).to be_empty
    end

    context "with a remote store" do
      before do
        SiteSetting.s3_access_key_id = "s3-access-key-id"
        SiteSetting.s3_secret_access_key = "s3-secret-access-key"
        SiteSetting.s3_backup_bucket = "backup-bucket"
        SiteSetting.backup_location = BackupLocationSiteSetting::S3
      end

      it "uploads the downloaded file to the remote store" do
        stub_download

        store = importer.store
        allow(store).to receive(:file).and_return(nil)
        allow(store).to receive(:upload_file)
        allow(DiskSpace).to receive(:free).with(Dir.tmpdir).and_return(10.gigabytes)

        importer.import

        expect(BackupRestore::BackupFileHandler).to have_received(:download) do |_source, **options|
          expect(options[:max_file_size]).to eq(9.gigabytes)
        end
        expect(store).to have_received(:upload_file) do |filename, path, content_type|
          expect(filename).to eq("backup.tar.gz")
          expect(content_type).to eq("application/gzip")
          expect(File.dirname(path, 2)).to eq(Dir.tmpdir)
          expect(File.exist?(path)).to eq(false)
        end
      end
    end
  end
end
