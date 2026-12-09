# frozen_string_literal: true

RSpec.describe MemberOnboarding::UpdateProgress do
  describe described_class::Contract, type: :model do
    it { is_expected.to allow_values(true, false, nil).for(:seen) }

    it "requires completed to be a boolean when an item is given" do
      expect(described_class.new(item_id: 1, completed: nil)).to be_invalid
      expect(described_class.new(item_id: 1, completed: true)).to be_valid
      expect(described_class.new(item_id: 1, completed: false)).to be_valid
    end

    it "accepts progress without an item" do
      expect(described_class.new(minimized: true, dismissed: false)).to be_valid
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, guardian: user.guardian) }

    fab!(:user)
    fab!(:other_user, :user)

    let(:params) { {} }
    let(:seeds) { MemberOnboarding::Item.where.not(seed_key: nil).index_by(&:seed_key) }
    let(:profile_picture) { seeds["profile_picture"] }
    let(:profile) { seeds["profile"] }
    let(:guidelines) { seeds["guidelines"] }
    let(:default_items) { [profile_picture, profile, guidelines] }

    def update(for_user = user, **params)
      described_class.call(params:, guardian: for_user.guardian)
    end

    before { SiteSetting.enable_member_onboarding = true }

    context "when the feature is disabled" do
      let(:params) { { dismissed: true } }

      before { SiteSetting.enable_member_onboarding = false }

      it { is_expected.to fail_a_policy(:member_onboarding_enabled) }

      it "does not store any state" do
        expect { result }.not_to change { MemberOnboarding::UserState.count }
      end
    end

    context "when the item is not part of the checklist" do
      let(:params) { { item_id: seeds["notifications"].id, completed: true } }

      it { is_expected.to fail_a_policy(:items_exist) }

      it "does not store any state" do
        expect { result }.not_to change { MemberOnboarding::UserItem.count }
      end
    end

    context "when the clicked item is not part of the checklist" do
      let(:params) { { seen: true, clicked_item_id: 0 } }

      it { is_expected.to fail_a_policy(:items_exist) }

      it "does not record the impression" do
        expect { result }.not_to change { MemberOnboarding::UserState.count }
      end
    end

    context "when the completed flag is not a boolean" do
      let(:params) { { item_id: profile.id, completed: nil } }

      it { is_expected.to fail_a_contract }
    end

    it "returns the checklist with no progress for a new member" do
      expect(result).to run_successfully
      expect(result.progress).to eq(
        items: default_items.map(&:as_checklist_json),
        completed_ids: [],
        minimized: false,
        dismissed: false,
      )
    end

    it "saves completion and reverses it" do
      expect(update(item_id: profile.id, completed: true).progress[:completed_ids]).to eq(
        [profile.id],
      )
      expect(update(item_id: profile.id, completed: false).progress[:completed_ids]).to eq([])
    end

    it "saves minimization and dismissal, and lets a dismissal be undone" do
      update(minimized: true)
      expect(update(dismissed: true).progress).to include(minimized: true, dismissed: true)
      expect(update(dismissed: false).progress).to include(dismissed: false)
    end

    it "keeps each member's progress separate" do
      update(item_id: profile.id, completed: true, minimized: true, dismissed: true)

      expect(update(other_user, seen: true).progress).to include(
        completed_ids: [],
        minimized: false,
        dismissed: false,
      )
    end

    it "dismisses the checklist together with the final completion" do
      [profile_picture, profile].each do |item|
        progress = update(item_id: item.id, completed: true, seen: true).progress
        expect(progress[:dismissed]).to eq(false)
      end

      progress = update(item_id: guidelines.id, completed: true, seen: true).progress

      expect(progress).to include(completed_ids: default_items.map(&:id), dismissed: true)
      expect(MemberOnboarding::Reporting.summary).to include(
        "completed" => 1,
        "dismissed" => 1,
        "dismissed_without_completion" => 0,
      )
    end

    it "does not dismiss a checklist that was completed before the last item was undone" do
      default_items.each { |item| update(item_id: item.id, completed: true) }
      update(dismissed: false)

      progress = update(item_id: profile.id, completed: false).progress

      expect(progress).to include(
        dismissed: false,
        completed_ids: [profile_picture.id, guidelines.id],
      )
    end

    it "records the first impression once and ignores it after dismissal" do
      freeze_time(Time.utc(2026, 1, 1)) { update(seen: true) }
      freeze_time(Time.utc(2026, 2, 1)) { update(seen: true) }

      expect(user.reload.member_onboarding_user_state.seen_at).to eq_time(Time.utc(2026, 1, 1))

      update(other_user, dismissed: true)
      update(other_user, seen: true)
      expect(other_user.reload.member_onboarding_user_state.seen_at).to eq(nil)
    end

    it "does not record an impression when the checklist is empty" do
      MemberOnboarding::Item.update_all(position: nil)

      update(seen: true)

      expect(user.reload.member_onboarding_user_state&.seen_at).to eq(nil)
    end

    it "records the first click on an item once" do
      freeze_time(Time.utc(2026, 1, 1)) { update(clicked_item_id: profile.id) }
      freeze_time(Time.utc(2026, 2, 1)) { update(clicked_item_id: profile.id) }

      expect(
        user.member_onboarding_user_items.find_by!(item_id: profile.id).first_clicked_at,
      ).to eq_time(Time.utc(2026, 1, 1))
    end

    it "marks all links as clicked once every item was clicked" do
      default_items.first(2).each { |item| update(clicked_item_id: item.id) }
      expect(user.reload.member_onboarding_user_state&.clicked_all_at).to eq(nil)

      update(clicked_item_id: guidelines.id)

      expect(user.reload.member_onboarding_user_state.clicked_all_at).to be_present
    end

    it "retains progress for edited items and ignores progress for removed items" do
      update(item_id: profile.id, completed: true)

      profile.update!(title: "Updated profile title")
      expect(update.progress[:completed_ids]).to eq([profile.id])

      profile.update!(position: nil)
      expect(update.progress).to include(completed_ids: [])
    end

    it "starts new items incomplete" do
      update(item_id: profile.id, completed: true)
      added =
        MemberOnboarding::Item.create!(
          position: 3,
          title: "New",
          description: "",
          link_type: "custom",
          url: "/new",
          button_text: "Go",
        )

      progress = update.progress

      expect(progress[:items].map { |item| item[:id] }).to include(added.id)
      expect(progress[:completed_ids]).to eq([profile.id])
    end
  end
end
