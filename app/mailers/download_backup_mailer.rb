# frozen_string_literal: true

class DownloadBackupMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  def send_email(to_address, backup_file_path, sha256: nil)
    build_email(
      to_address,
      template: "download_backup_mailer",
      backup_file_path: backup_file_path,
      backup_sha256: sha256,
      body_suffix_key: sha256.present? ? "download_backup_mailer.checksum_instructions" : nil,
    )
  end
end
