# frozen_string_literal: true

RSpec.describe MemberOnboarding::UpdateProgress do
  describe described_class::Contract, type: :model do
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
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:user)
    fab!(:other_user, :user)

    let(:params) { {} }
    let(:dependencies) { { guardian: user.guardian } }
    let(:seeds) { MemberOnboarding::Item.where.not(seed_key: nil).index_by(&:seed_key) }
    let(:profile_picture) { seeds["profile_picture"] }
    let(:profile) { seeds["profile"] }
    let(:guidelines) { seeds["guidelines"] }
    let(:default_items) { [profile_picture, profile, guidelines] }

    def update(for_user = user, **params)
      result = described_class.call(params:, guardian: for_user.guardian)
      expect(result).to run_successfully
      result.progress
    end

    before { SiteSetting.enable_member_onboarding = true }

    context "when the completion flag is missing for an item" do
      let(:params) { { item_id: profile.id, completed: nil } }

      it { is_expected.to fail_a_contract }
    end

    context "when the actor is anonymous" do
      let(:dependencies) { { guardian: Guardian.new } }

      it { is_expected.to fail_to_find_a_model(:user) }
    end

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
      let(:params) { { clicked_item_id: 0 } }

      it { is_expected.to fail_a_policy(:items_exist) }

      it "does not record the impression" do
        expect { result }.not_to change { MemberOnboarding::UserState.count }
      end
    end

    it "returns the checklist with no progress for a new member" do
      expect(result).to run_successfully
      expect(result.progress.items).to eq(default_items)
      expect(result.progress.completed_ids).to be_empty
      expect(result.progress.state).to have_attributes(
        minimized: false,
        dismissed_at: nil,
        seen_at: be_present,
      )
    end

    it "returns the saved progress even after another update undoes it" do
      checked = update(item_id: profile.id, completed: true)
      unchecked = update(item_id: profile.id, completed: false)

      expect(checked.completed_ids).to eq([profile.id])
      expect(unchecked.completed_ids).to be_empty
    end

    it "saves minimization and dismissal, and lets a dismissal be undone" do
      update(minimized: true)
      expect(update(dismissed: true).state).to have_attributes(
        minimized: true,
        dismissed_at: be_present,
      )
      expect(update(dismissed: false).state.dismissed_at).to be_nil
    end

    it "keeps each member's progress separate" do
      update(item_id: profile.id, completed: true, minimized: true, dismissed: true)

      progress = update(other_user)

      expect(progress.completed_ids).to be_empty
      expect(progress.state).to have_attributes(minimized: false, dismissed_at: nil)
    end

    it "dismisses the checklist together with the final completion" do
      [profile_picture, profile].each do |item|
        progress = update(item_id: item.id, completed: true)
        expect(progress.state.dismissed_at).to be_nil
      end

      progress = update(item_id: guidelines.id, completed: true)

      expect(progress.completed_ids).to eq(default_items.map(&:id))
      expect(progress.state.dismissed_at).to be_present
      expect(MemberOnboarding::Reporting.summary).to include(
        "completed" => 1,
        "dismissed" => 1,
        "dismissed_without_completion" => 0,
      )
    end

    it "does not dismiss a checklist that was completed before the last item was undone" do
      default_items.each { |item| update(item_id: item.id, completed: true) }
      update(dismissed: false)

      progress = update(item_id: profile.id, completed: false)

      expect(progress.state.dismissed_at).to be_nil
      expect(progress.completed_ids).to eq([profile_picture.id, guidelines.id])
    end

    it "records the first impression once and ignores it after dismissal" do
      freeze_time(Time.utc(2026, 1, 1)) { update }
      freeze_time(Time.utc(2026, 2, 1)) { update }

      expect(user.reload.member_onboarding_user_state.seen_at).to eq_time(Time.utc(2026, 1, 1))

      other_user.create_member_onboarding_user_state!(dismissed_at: Time.zone.now)
      update(other_user)
      expect(other_user.reload.member_onboarding_user_state.seen_at).to eq(nil)
    end

    it "does not record an impression when the checklist is empty" do
      MemberOnboarding::Item.update_all(position: nil)

      update

      expect(user.reload.member_onboarding_user_state&.seen_at).to eq(nil)
    end

    context "when the same item is clicked and completed together" do
      let(:params) { { clicked_item_id: profile.id, item_id: profile.id, completed: true } }

      it "keeps both first timestamps on a retry" do
        original_time = Time.utc(2026, 1, 1)
        freeze_time(original_time) { expect(result).to run_successfully }
        freeze_time(original_time + 1.day) { update(**params) }

        expect(user.member_onboarding_user_items.sole).to have_attributes(
          item_id: profile.id,
          first_clicked_at: eq_time(original_time),
          first_completed_at: eq_time(original_time),
        )
      end
    end

    it "tracks clicks independently and returns completions in checklist order" do
      update(item_id: profile.id, completed: true)
      profile.update!(position: 3)

      progress =
        update(item_id: guidelines.id, completed: true, clicked_item_id: profile_picture.id)

      expect(progress.completed_ids).to eq([guidelines.id, profile.id])
      expect(
        user.member_onboarding_user_items.where.not(first_clicked_at: nil).pluck(:item_id),
      ).to eq([profile_picture.id])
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
      expect(update.completed_ids).to eq([profile.id])

      profile.update!(position: nil)
      expect(update.completed_ids).to be_empty
    end

    it "starts new items incomplete" do
      update(item_id: profile.id, completed: true)
      added = seeds["notifications"]
      added.update!(position: 3)

      progress = update

      expect(progress.items).to eq([*default_items, added])
      expect(progress.completed_ids).to eq([profile.id])
    end
  end
end
