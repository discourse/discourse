# frozen_string_literal: true

require "backup_restore"
require "backup_restore/backup_store"

module Jobs
  class DownloadBackupEmail < ::Jobs::Base
    sidekiq_options queue: "critical"

    def execute(args)
      user_id = args[:user_id]
      user = User.find_by(id: user_id)
      raise Discourse::InvalidParameters.new(:user_id) unless user

      backup_file_path = args[:backup_file_path]
      raise Discourse::InvalidParameters.new(:backup_file_path) if backup_file_path.blank?

      checksum = local_backup_checksum(args[:backup_filename])

      backup_file_path = URI(backup_file_path)
      backup_file_path.query = { token: EmailBackupToken.set(user.id) }.to_param

      message = DownloadBackupMailer.send_email(user.email, backup_file_path.to_s, sha256: checksum)
      Email::Sender.new(message, :download_backup_message).send
    end

    private

    def local_backup_checksum(filename)
      return if filename.blank?

      store = BackupRestore::BackupStore.create
      return if store.remote?

      backup = store.file(filename, include_download_source: true)
      return unless backup

      digest = OpenSSL::Digest.new("SHA256")

      File.open(backup.source, "rb") do |file|
        buffer = String.new

        digest.update(buffer) while file.read(1.megabyte, buffer)
      end

      digest.hexdigest
    rescue Errno::ENOENT
      nil
    end
  end
end
