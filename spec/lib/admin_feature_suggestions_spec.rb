# frozen_string_literal: true

RSpec.describe AdminFeatureSuggestions do
  def suggestion(setting) = described_class.all.find { _1[:setting] == setting }

  it "suggests Badges once enough people joined, if it's off" do
    SiteSetting.enable_badges = false
    stub_const(described_class, "MIN_NEW_MEMBERS", 2) do
      Fabricate(:user)
      Fabricate(:user, created_at: 31.days.ago)
      expect(suggestion(:enable_badges)).to be_nil

      Fabricate(:user)
      expect(suggestion(:enable_badges)).to eq(
        setting: :enable_badges,
        reason: :new_members,
        count: 2,
      )

      SiteSetting.enable_badges = true
      expect(suggestion(:enable_badges)).to be_nil
    end
  end

  context "with plugins" do
    before { skip("needs plugins") if !SiteSetting.has_setting?(:solved_enabled) }

    it "suggests Solved for a support category until a category uses it" do
      Fabricate(:category, name: "Helpful tips")
      expect(suggestion(:solved_enabled)).to be_nil

      category = Fabricate(:category, name: "Product support")
      expect(suggestion(:solved_enabled)).to eq(
        setting: :solved_enabled,
        reason: :support_category,
        name: "Product support",
      )

      DiscourseSolved::CategorySetting.create!(category:, enable_accepted_answers: true)
      expect(suggestion(:solved_enabled)).to be_nil
    end

    it "suggests Chat once enough members are active, and Assign once there's a team" do
      SiteSetting.chat_enabled = false
      SiteSetting.assign_enabled = false
      stub_const(described_class, "MIN_ACTIVE_MEMBERS", 3) do
        2.times { Fabricate(:moderator, last_seen_at: 1.day.ago) }
        Fabricate(:user, last_seen_at: 8.days.ago)
        expect(suggestion(:chat_enabled)).to be_nil
        expect(suggestion(:assign_enabled)).to be_nil

        Fabricate(:admin, last_seen_at: 1.day.ago)
        expect(suggestion(:chat_enabled)).to include(reason: :active_members, count: 3)
        expect(suggestion(:assign_enabled)).to include(reason: :staff, count: 3)
      end
    end
  end
end
