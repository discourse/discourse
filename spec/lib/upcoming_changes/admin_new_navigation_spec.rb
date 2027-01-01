# frozen_string_literal: true

RSpec.describe UpcomingChanges do
  describe "admin_new_navigation" do
    fab!(:admin)

    it "is an experimental upcoming change for admins" do
      expect(described_class.change_metadata(:admin_new_navigation)).to include(
        status: :experimental,
        impact_type: "feature",
        impact_role: "admins",
        learn_more_url: "https://meta.discourse.org/t/-/420271",
      )
    end

    it "is off by default" do
      expect(SiteSetting.admin_new_navigation).to eq(false)
      expect(described_class.enabled_for_user?(:admin_new_navigation, admin)).to eq(false)
    end

    it "is sent to the client" do
      expect(SiteSetting.client_settings_json).to include('"admin_new_navigation":false')
    end
  end
end
