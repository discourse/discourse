# frozen_string_literal: true

RSpec.describe Jobs::ImportBackupFromUrl do
  subject(:job) { described_class.new }

  fab!(:admin)

  let(:url) { "https://example.com/backups/backup.tar.gz" }
  let(:filename) { "backup.tar.gz" }
  let(:path) { File.join(BackupRestore::LocalBackupStore.base_directory, filename) }

  before { SiteSetting.backup_location = BackupLocationSiteSetting::LOCAL }

  after { File.delete(path) if File.exist?(path) }

  def stub_download
    stub_request(:get, url).to_return(body: "test backup")
  end

  def last_private_message_raw
    Topic
      .where(archetype: Archetype.private_message)
      .joins(:posts)
      .order("topics.id DESC")
      .limit(1)
      .first
      &.posts
      &.first
      &.raw
  end

  it "limits imports to one job across the cluster" do
    expect(described_class.get_cluster_concurrency).to eq(1)
  end

  it "raises when the url is missing" do
    expect { job.execute(user_id: admin.id) }.to raise_error(Discourse::InvalidParameters)
  end

  it "imports the backup and notifies the user" do
    stub_download

    expect { job.execute(url:, user_id: admin.id) }.to change {
      Topic.where(archetype: Archetype.private_message).count
    }.by(1)

    expect(File.exist?(path)).to eq(true)
    expect(last_private_message_raw).to include(filename)
  end

  it "publishes the updated backup list on message bus" do
    stub_download

    messages = MessageBus.track_publish("/admin/backups") { job.execute(url:, user_id: admin.id) }

    expect(messages.length).to eq(1)
    expect(messages.first.data.map { |f| f[:filename] || f["filename"] }).to include(filename)
  end

  it "notifies the user when the import fails" do
    allow(BackupRestore::BackupFileHandler).to receive(:download).and_raise(
      StandardError.new("boom"),
    )

    expect { job.execute(url:, user_id: admin.id) }.to raise_error(StandardError, "boom")

    expect(File.exist?(path)).to eq(false)
    expect(last_private_message_raw).to include("boom")
  end

  it "does not overwrite an existing backup file" do
    stub_download
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "existing")

    expect { job.execute(url:, user_id: admin.id) }.to raise_error(
      BackupRestore::BackupStore::BackupFileExists,
    )

    expect(File.read(path)).to eq("existing")
    expect(last_private_message_raw).to include("already exists")
  end
end
