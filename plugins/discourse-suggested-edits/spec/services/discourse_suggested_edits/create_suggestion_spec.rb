# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::CreateSuggestion do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:post_id) }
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

    let(:params) { { post_id:, raw:, reason: } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:post_id) { post.id }
    let(:raw) { "Line one\nLine TWO\nLine three\n" }
    let(:reason) { "Fixed typo" }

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

    context "when post is not found" do
      let(:post_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:post) }
    end

    context "when user cannot suggest edits" do
      fab!(:acting_user, :user)

      it { is_expected.to fail_a_policy(:can_suggest_edit) }
    end

    context "when raw is shorter than a first post may be" do
      let(:raw) { "a" * (SiteSetting.min_first_post_length - 1) }

      it { is_expected.to fail_a_step(:validate_payload) }
    end

    context "when raw is unchanged" do
      let(:raw) { post.raw }

      it { is_expected.to fail_a_step(:ensure_raw_changed) }
    end

    context "when user already has a pending suggestion for the post" do
      before do
        Fabricate(
          :suggested_edit,
          post: post,
          user: acting_user,
          raw_suggestion: "Line one\nLine two\nLine THREE\n",
          base_post_version: post.version,
        )
      end

      it { is_expected.to fail_with_an_invalid_model(:suggested_edit) }
    end

    context "when the post changed since the suggestion was started" do
      let(:params) { { post_id:, raw:, reason:, original_text: "Line one\nLine 2\nLine three\n" } }

      it { is_expected.to fail_a_step(:ensure_post_unchanged) }
    end

    context "when the post is edited after it was loaded" do
      let(:params) { { post_id:, raw:, reason:, original_text: post.raw } }

      def after_loading(attributes)
        dependencies[:guardian].define_singleton_method(:can_see?) do |object|
          Post.where(id: object.id).update_all(attributes) if object.is_a?(Post)
          super(object)
        end
      end

      it "compares against the locked post" do
        after_loading(raw: "Rewritten meanwhile", version: 2)
        expect(result).to fail_a_step(:ensure_post_unchanged)
      end

      it "checks permissions on the locked post" do
        after_loading(locked_by_id: Discourse.system_user.id)
        expect(result).to fail_a_policy(:can_suggest_edit)
      end
    end

    context "when the diff is too large to split into hunks" do
      let(:raw) { (1..400).map { |number| "new #{number}\n" }.join }

      before { post.update_columns(raw: (1..400).map { |number| "old #{number}\n" }.join) }

      it "stores the whole post as one change" do
        expect(result).to run_successfully
        expect(result.suggested_edit.edit_changes.sole).to have_attributes(
          start_offset: 0,
          before_text: post.reload.raw,
          after_text: raw,
        )
      end
    end

    context "when everything is valid" do
      let(:params) { { post_id:, raw:, reason:, original_text: post.raw } }

      it "creates a pending suggestion with extracted changes and tells reviewers" do
        messages = MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") { result }

        expect(result).to run_successfully
        expect(post.suggested_edits.sole).to have_attributes(
          status: "pending",
          raw_suggestion: raw,
          reason: reason,
          edit_changes: [be_present],
        )
        expect(messages.sole.data).to eq(type: "suggested_edits_changed", pending_count: 1)
      end
    end
  end
end
