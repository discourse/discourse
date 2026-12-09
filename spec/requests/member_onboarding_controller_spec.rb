# frozen_string_literal: true

RSpec.describe MemberOnboardingController do
  fab!(:user)

  let(:profile) { MemberOnboarding::Item.find_by!(seed_key: "profile") }

  before { SiteSetting.enable_member_onboarding = true }

  describe "#update" do
    it "requires login" do
      put "/member-onboarding/checklist.json", params: { dismissed: true }, as: :json

      expect(response.status).to eq(403)
    end

    it "returns 404 when the feature is disabled" do
      sign_in(user)
      SiteSetting.enable_member_onboarding = false

      put "/member-onboarding/checklist.json", params: { dismissed: true }, as: :json

      expect(response.status).to eq(404)
    end

    it "saves progress and returns the member's checklist" do
      sign_in(user)

      put "/member-onboarding/checklist.json",
          params: {
            item_id: profile.id,
            completed: true,
            minimized: true,
          },
          as: :json

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "completed_ids" => [profile.id],
        "minimized" => true,
        "dismissed" => false,
      )
      expect(response.parsed_body["items"].map { |item| item["id"] }).to eq(
        MemberOnboarding::Checklist.load.items.map(&:id),
      )
    end

    it "ignores a user id sent by the client" do
      other_user = Fabricate(:user)
      sign_in(user)

      put "/member-onboarding/checklist.json",
          params: {
            user_id: other_user.id,
            item_id: profile.id,
            completed: true,
          },
          as: :json

      expect(user.member_onboarding_user_items.pluck(:item_id)).to eq([profile.id])
      expect(other_user.member_onboarding_user_items).to be_empty
    end

    it "rejects unknown items with a 400" do
      sign_in(user)

      put "/member-onboarding/checklist.json", params: { item_id: 0, completed: true }, as: :json

      expect(response.status).to eq(400)
    end

    it "rejects invalid state with a 400 and the validation errors" do
      sign_in(user)

      put "/member-onboarding/checklist.json", params: { item_id: profile.id }, as: :json

      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to be_present
    end
  end
end
