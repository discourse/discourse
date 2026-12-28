# frozen_string_literal: true

RSpec.describe UserCardSerializer do
  fab!(:viewer) { Fabricate(:user, trust_level: TrustLevel[2]) }
  fab!(:target) { Fabricate(:user, trust_level: TrustLevel[2]) }

  before do
    SiteSetting.live_enabled = true
    SiteSetting.live_allowed_groups =
      "#{Group::AUTO_GROUPS[:anonymous_users]}|#{Group::AUTO_GROUPS[:logged_in_users]}"
  end

  def serialize(user, scope_user)
    described_class.new(user, scope: scope_user.guardian, root: false).as_json
  end

  describe "#live_can_call" do
    it "is true for a callable user when the viewer may start direct calls, false for oneself" do
      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]

      expect(serialize(target, viewer)[:live_can_call]).to eq(true)
      expect(serialize(viewer, viewer)[:live_can_call]).to eq(false)
    end

    it "is false for a target outside the live-room groups" do
      SiteSetting.live_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      outsider = Fabricate(:user, trust_level: TrustLevel[0])

      expect(serialize(outsider, viewer)[:live_can_call]).to eq(false)
    end

    it "is false when the target has muted the viewer" do
      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      MutedUser.create!(user_id: target.id, muted_user_id: viewer.id)

      expect(serialize(target, viewer)[:live_can_call]).to eq(false)
    end

    it "is false when the target does not accept personal messages from the viewer" do
      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      target.user_option.update!(allow_private_messages: false)

      expect(serialize(target, viewer)[:live_can_call]).to eq(false)
    end

    it "is false for a silenced viewer, except for staff targets who are exempt" do
      SiteSetting.live_direct_calls_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
      viewer.update!(silenced_till: 1.year.from_now)
      admin = Fabricate(:admin)

      expect(serialize(target, viewer)[:live_can_call]).to eq(false)
      expect(serialize(admin, viewer)[:live_can_call]).to eq(true)
    end

    it "is included for staff by default and omitted for non-staff or when disabled" do
      admin = Fabricate(:admin)

      expect(serialize(target, admin)[:live_can_call]).to eq(true)
      expect(serialize(target, viewer)).not_to have_key(:live_can_call)

      SiteSetting.live_direct_calls_allowed_groups = ""
      expect(serialize(target, admin)).not_to have_key(:live_can_call)
    end
  end
end
