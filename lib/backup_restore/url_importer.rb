# frozen_string_literal: true

require "backup_restore/backup_file_handler"
require "backup_restore/backup_store"
require "backup_restore/local_backup_store"

module BackupRestore
  class UrlImporter
    InvalidUrl = Class.new(Discourse::InvalidParameters)
    InvalidFilename = Class.new(Discourse::InvalidParameters)

    # Keep headroom so a download cannot fill the volume that also hosts
    # the local backup store or the database when staging for a remote store.
    DOWNLOAD_SPACE_RESERVE = 1.gigabyte

    attr_reader :url, :filename, :validate_uri

    def initialize(url, validate_uri: true)
      @url = url
      @validate_uri = validate_uri
      @filename = parse_filename
    end

    def store
      @store ||= BackupRestore::BackupStore.create
    end

    def import
      if store.file(filename).present?
        raise BackupStore::BackupFileExists.new(I18n.t("backup.file_exists"))
      end

      # Keep partial files out of the backup list and publish locally with a single rename.
      directory = store.remote? ? Dir.tmpdir : LocalBackupStore.base_directory
      max_size = DiskSpace.free(directory) - DOWNLOAD_SPACE_RESERVE
      if max_size <= 0
        raise BackupStore::StorageError,
              "Not enough free disk space in #{directory} to import the backup."
      end

      Dir.mktmpdir("backup-import-", directory) do |tmp_dir|
        tmpfile =
          BackupFileHandler.download(
            url,
            validate_uri: validate_uri,
            max_file_size: max_size,
            tmp_dir: tmp_dir,
          )

        if store.remote?
          content_type = MiniMime.lookup_by_filename(filename)&.content_type
          store.upload_file(filename, tmpfile.path, content_type)
        else
          File.rename(tmpfile.path, File.join(directory, filename))
        end
      ensure
        tmpfile&.close!
      end

      filename
    end

    private

    def parse_filename
      uri = URI.parse(url.to_s)
      raise InvalidUrl unless uri.is_a?(URI::HTTP) && uri.host.present?

      filename = File.basename(uri.path.to_s)
      raise InvalidFilename if !valid_filename?(filename) || !valid_extension?(filename)

      filename
    rescue URI::InvalidURIError
      raise InvalidUrl
    end

    def valid_filename?(filename)
      !!(/\A[a-zA-Z0-9._-]+\z/ =~ filename)
    end

    def valid_extension?(filename)
      !!(/\.(tar\.gz|t?gz)\z/i =~ filename)
    end
  end
end
