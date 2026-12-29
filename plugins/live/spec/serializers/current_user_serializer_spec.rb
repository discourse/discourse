# frozen_string_literal: true

RSpec.describe CurrentUserSerializer do
  fab!(:user)

  before { SiteSetting.live_enabled = true }

  def permission
    described_class.new(user, scope: user.guardian, root: false).as_json[:live_can_send_files]
  end

  it "serializes false by default and true for permitted senders" do
    expect(permission).to eq(false)
    SiteSetting.live_file_transfer_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
    expect(permission).to eq(true)
    SiteSetting.live_enabled = false
    expect(permission).to be_nil # Plugin fields are omitted when Live is disabled.
  end

  describe "#live_can_start_call" do
    def can_start_call
      described_class.new(user, scope: user.guardian, root: false).as_json[:live_can_start_call]
    end

    it "serializes true for staff and false for regular users by default, and nil when Live is disabled" do
      admin = Fabricate(:admin)
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]

      expect(can_start_call).to eq(false)
      expect(
        described_class.new(admin, scope: admin.guardian, root: false).as_json[
          :live_can_start_call
        ],
      ).to eq(true)

      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      expect(can_start_call).to eq(true)

      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:staff]
      expect(can_start_call).to eq(false)

      SiteSetting.live_enabled = false
      expect(can_start_call).to be_nil
    end
  end

  describe "#live_can_record_locally" do
    def can_record_locally
      described_class.new(user, scope: user.guardian, root: false).as_json[:live_can_record_locally]
    end

    it "serializes true by default for logged-in users, false when cleared, and nil when Live is disabled" do
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:logged_in_users]
      expect(can_record_locally).to eq(true)

      SiteSetting.live_local_recording_allowed_groups = ""
      expect(can_record_locally).to eq(false)

      SiteSetting.live_enabled = false
      expect(can_record_locally).to be_nil
    end
  end
end
