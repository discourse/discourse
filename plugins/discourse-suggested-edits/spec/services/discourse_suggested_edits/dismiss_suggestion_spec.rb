# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::DismissSuggestion do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:suggestion_id) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:category)
    fab!(:tag)
    fab!(:suggest_group, :group)
    fab!(:review_group, :group)
    fab!(:suggester) { Fabricate(:user, groups: [suggest_group]) }
    fab!(:acting_user) { Fabricate(:user, groups: [review_group]) }
    fab!(:topic) { Fabricate(:topic, category: category, tags: [tag]) }
    fab!(:post) { Fabricate(:post, topic: topic, post_number: 1, raw: "Original content here.\n") }
    fab!(:suggested_edit) do
      Fabricate(:suggested_edit, post: post, user: suggester, base_post_version: post.version)
    end

    let(:params) { { suggestion_id: suggested_edit.id } }
    let(:dependencies) { { guardian: acting_user.guardian } }

    before do
      SiteSetting.suggested_edits_enabled = true
      SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
      SiteSetting.suggested_edits_review_groups = review_group.id.to_s
      SiteSetting.suggested_edits_included_categories = category.id.to_s
    end

    context "when contract is invalid" do
      let(:params) { { suggestion_id: nil } }

      it { is_expected.to fail_a_contract }
    end

    context "when suggested edit is not found" do
      let(:params) { { suggestion_id: 0 } }

      it { is_expected.to fail_to_find_a_model(:suggested_edit) }
    end

    context "when user cannot see the post" do
      before do
        post.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
      end

      it { is_expected.to fail_a_policy(:can_see_post) }
    end

    context "when user cannot review the suggested edit" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_review_suggested_edit) }
    end

    context "when the suggestion is stale" do
      before { suggested_edit.update!(status: :stale) }

      it "dismisses it" do
        expect(result).to run_successfully
        expect(suggested_edit.reload).to be_dismissed
      end
    end

    context "when the suggestion is already resolved" do
      before { suggested_edit.update!(status: :withdrawn) }

      it { is_expected.to fail_a_policy(:suggestion_is_unresolved) }
    end

    context "when the suggestion is applied after it was loaded" do
      it "leaves it applied" do
        dependencies[:guardian].define_singleton_method(:can_see?) do |post|
          SuggestedEdit.where(post_id: post.id).update_all(status: :applied)
          super(post)
        end

        expect(result).to fail_a_policy(:suggestion_is_unresolved)
        expect(suggested_edit.reload).to be_applied
      end
    end

    context "when everything is ok" do
      it "dismisses the suggested edit and publishes the updates" do
        messages = MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") { result }

        expect(result).to run_successfully
        expect(suggested_edit.reload).to be_dismissed
        expect(messages.map(&:data)).to contain_exactly(
          { type: "suggested_edits_changed", pending_count: 0 },
          { type: "suggested_edit_resolved", suggestion_id: suggested_edit.id },
        )
        expect(messages.last.user_ids).to eq([suggester.id])
      end
    end
  end
end
