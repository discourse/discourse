# frozen_string_literal: true

RSpec.describe Jobs::DownloadBackupEmail do
  fab!(:user, :admin)

  before { SiteSetting.simple_email_subject = true }

  it "emails a tokenized backup download link" do
    described_class.new.execute(user_id: user.id, backup_file_path: "http://some.example.test/")

    email = ActionMailer::Base.deliveries.last

    expect(email.subject).to eq(
      I18n.t("download_backup_mailer.subject_template_improved", email_prefix: SiteSetting.title),
    )

    expect(email.body.raw_source).to include(
      "http://some.example.test/?token=#{EmailBackupToken.get(user.id)}",
    )
  end

  it "includes a SHA-256 checksum for a local backup" do
    SiteSetting.backup_location = BackupLocationSiteSetting::LOCAL
    BackupRestore::BackupStore.create

    Tempfile.create(
      %w[backup-checksum- .tar.gz],
      BackupRestore::LocalBackupStore.base_directory,
    ) do |file|
      file.write("test backup")
      file.flush

      described_class.new.execute(
        user_id: user.id,
        backup_file_path: "http://some.example.test/",
        backup_filename: File.basename(file.path),
      )

      email = ActionMailer::Base.deliveries.last

      expect(email.body.raw_source).to include(Digest::SHA256.hexdigest("test backup"))
    end
  end

  it "does not calculate a checksum for remote backups" do
    store = instance_double(BackupRestore::BackupStore, remote?: true)

    allow(BackupRestore::BackupStore).to receive(:create).and_return(store)

    described_class.new.execute(
      user_id: user.id,
      backup_file_path: "http://some.example.test/",
      backup_filename: "backup.tar.gz",
    )

    email = ActionMailer::Base.deliveries.last

    expect(email.body.raw_source).not_to include("SHA-256 checksum")
  end
end
