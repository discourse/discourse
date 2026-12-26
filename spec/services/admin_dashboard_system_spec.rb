# frozen_string_literal: true

RSpec.describe AdminDashboardSystem do
  fab!(:admin)
  fab!(:moderator)

  let(:storage_stats) do
    { backups: { used_bytes: 10, free_bytes: 20 }, uploads: { used_bytes: 30, free_bytes: nil } }
  end

  before { Report.stubs(:find_cached).with("storage_stats").returns({ data: storage_stats }) }

  def build(user) = described_class.build(guardian: user.guardian)

  # parity: dashboard.system.api.storage
  it "gives admins backup and upload storage, marking stores on S3 as remote" do
    setup_s3
    SiteSetting.s3_backup_bucket = "backups"
    SiteSetting.backup_location = BackupLocationSiteSetting::S3

    expect(build(admin)[:storage]).to eq(
      backups: {
        used_bytes: 10,
        free_bytes: 20,
        remote: true,
      },
      uploads: {
        used_bytes: 30,
        free_bytes: nil,
        remote: true,
      },
    )
  end

  # parity: dashboard.system.api.storage.unavailable
  it "leaves storage out when the report fails" do
    Report.stubs(:find_cached).with("storage_stats").returns(nil)
    Report.stubs(:find).with("storage_stats").returns(stub(error: :timeout))

    expect(build(admin)[:storage]).to be_nil
  end

  # parity: dashboard.system.api.storage.moderator
  it "leaves backups out of the storage moderators get" do
    expect(build(moderator)[:storage].keys).to eq([:uploads])
  end
end
