# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::ReviseSuggestion do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:suggestion_id) }
    it { is_expected.to validate_presence_of(:raw) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:suggest_group, :group)
    fab!(:review_group, :group)
    fab!(:category)
    fab!(:tag)
    fab!(:acting_user) { Fabricate(:user, groups: [suggest_group]) }
    fab!(:topic) { Fabricate(:topic, category: category, tags: [tag]) }
    fab!(:post) do
      Fabricate(:post, topic: topic, post_number: 1, raw: "Line one\nLine two\nLine three\n")
    end
    fab!(:suggested_edit) do
      Fabricate(
        :suggested_edit_with_changes,
        post: post,
        user: acting_user,
        raw_suggestion: "Line one\nLine TWO\nLine three\n",
        base_post_version: post.version,
        reason: "Original reason",
      )
    end

    let(:params) { { suggestion_id:, raw:, reason: } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:suggestion_id) { suggested_edit.id }
    let(:raw) { "Line ONE\nLine two\nLine THREE\n" }
    let(:reason) { "Reworded" }

    before do
      SiteSetting.suggested_edits_enabled = true
      SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
      SiteSetting.suggested_edits_review_groups = review_group.id.to_s
      SiteSetting.suggested_edits_included_categories = category.id.to_s
    end

    context "when contract is invalid" do
      let(:raw) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when suggestion is not found" do
      let(:suggestion_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:suggested_edit) }
    end

    context "when user cannot revise the suggestion" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_update_suggested_edit) }
    end

    context "when the user can no longer suggest edits to the post" do
      before { suggest_group.remove(acting_user) }

      it { is_expected.to fail_a_policy(:can_suggest_edit) }
    end

    context "when payload validation fails" do
      let(:raw) { "a" * (SiteSetting.max_post_length + 1) }

      it { is_expected.to fail_a_step(:validate_payload) }
    end

    context "when suggestion is no longer pending" do
      before { suggested_edit.update!(status: :dismissed) }

      it { is_expected.to fail_a_step(:ensure_pending) }
    end

    context "when raw is unchanged from the source post" do
      let(:raw) { post.raw }

      it { is_expected.to fail_a_step(:ensure_raw_changed) }
    end

    context "when the post changed since the suggestion was started" do
      let(:params) do
        { suggestion_id:, raw:, reason:, original_text: "Line one\nLine 2\nLine three\n" }
      end

      it { is_expected.to fail_a_step(:ensure_post_unchanged) }
    end

    context "when everything is valid" do
      it "replaces suggestion content and changes, and tells reviewers" do
        params[:original_text] = post.raw
        messages = nil
        queries =
          track_sql_queries do
            messages = MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") { result }
          end

        expect(result).to run_successfully
        expect(suggested_edit.reload).to have_attributes(raw_suggestion: raw, reason: reason)
        expect(messages.sole.data).to eq(type: "suggested_edits_changed", pending_count: 1)
        expect(suggested_edit.edit_changes.pluck(:position)).to eq([0, 1])
        expect(queries.grep(/FOR UPDATE/).first(2).map { it[/FROM "(\w+)"/, 1] }).to eq(
          %w[posts suggested_edits],
        )
      end

      it "changes updated_at even when the content is the same, as the changes get new ids" do
        params.merge!(raw: suggested_edit.raw_suggestion, reason: suggested_edit.reason)
        suggested_edit.update_column(:updated_at, 1.hour.ago)

        expect { result }.to change { suggested_edit.reload.updated_at }.and change {
                suggested_edit.edit_changes.reload.pluck(:id)
              }
      end

      context "when reason is nil" do
        let(:reason) { nil }

        it "keeps the previous reason" do
          result
          expect(suggested_edit.reload.reason).to eq("Original reason")
        end
      end
    end
  end
end
