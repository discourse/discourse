# frozen_string_literal: true

RSpec.describe User::Suspend do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:user_id) }
    it { is_expected.to validate_presence_of(:reason) }
    it { is_expected.to validate_presence_of(:suspend_until) }
    it { is_expected.to validate_length_of(:reason).is_at_most(300) }
    it { is_expected.to allow_value("combative").for(:reason_key) }
    it { is_expected.not_to allow_values("custom", "unlisted", "combative.x").for(:reason_key) }

    context "with a preset reason" do
      subject(:contract) { described_class.new(reason: "custom text", reason_key: "combative") }

      it { is_expected.to allow_value("custom text").for(:reason) }

      it "rejects a preset text that is too long" do
        TranslationOverride.upsert!(:en, "admin_js.admin.user.suspend_reasons.combative", "x" * 301)
        contract.validate
        expect(contract.errors).to include(:reason)
      end

      it "uses the preset text instead of the sent reason" do
        expect(contract.reason).to eq(I18n.t("admin_js.admin.user.suspend_reasons.combative"))
      end
    end

    context "with a blank preset reason and a custom reason" do
      subject(:contract) { described_class.new(reason: "Spam", reason_key: "") }

      it "uses the custom reason" do
        expect(contract.reason_key).to be_nil
        expect(contract.reason).to eq("Spam")
      end
    end

    it do
      is_expected.to validate_length_of(:other_user_ids).as_array.is_at_most(
        User::MAX_SIMILAR_USERS,
      )
    end

    it do
      is_expected.to validate_inclusion_of(:post_action).in_array(
        %w[delete delete_replies delete_all edit none],
      ).allow_blank
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:admin)
    fab!(:user)
    fab!(:other_user, :user)

    let(:params) { { user_id:, reason:, suspend_until:, other_user_ids:, message: } }
    let(:dependencies) { { guardian: } }
    let(:guardian) { admin.guardian }
    let(:user_id) { user.id }
    let(:other_user_ids) { other_user.id }
    let(:reason) { "spam" }
    let(:message) { "it was spam" }
    let(:suspend_until) { 3.hours.from_now.to_s }

    context "when invalid data is provided" do
      let(:user_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when provided user does not exist" do
      let(:user_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:user) }
    end

    context "when user is already suspended" do
      before do
        UserSuspender.new(user, by_user: admin, suspended_till: suspend_until, reason:).suspend
      end

      it { is_expected.to fail_a_policy(:not_suspended_already) }
    end

    context "when all users cannot be suspended" do
      let(:other_user_ids) { [other_user.id, Fabricate(:admin).id].join(",") }

      it { is_expected.to fail_a_policy(:can_suspend_all_users) }
    end

    context "when everything's ok" do
      it "suspends all provided users" do
        result
        expect([user, other_user].map(&:reload)).to all be_suspended
      end

      it "deletes the selected post" do
        post = Fabricate(:post, user:)
        params.merge!(post_id: post.id, post_action: "delete")

        result

        expect(post.reload).to be_trashed
      end

      it "ignores a post authored by someone other than the suspended users" do
        post = Fabricate(:post)
        params.merge!(post_id: post.id, post_action: "delete")

        result

        expect(post.reload).not_to be_trashed
      end

      it "exposes the full reason in the result object" do
        expect(result[:full_reason]).to eq("spam\n\nit was spam")
      end
    end
  end
end
