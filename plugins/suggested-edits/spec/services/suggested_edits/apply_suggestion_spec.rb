# frozen_string_literal: true

RSpec.describe SuggestedEdits::ApplySuggestion do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:suggestion_id) }

    it "requires accepted_change_ids to be an array" do
      contract = described_class.new(suggestion_id: 1, accepted_change_ids: "1")
      expect(contract).not_to be_valid
      expect(contract.errors[:base]).to include(
        I18n.t("suggested_edits.errors.invalid_selected_changes"),
      )
    end

    it "requires change_overrides to be text" do
      contract =
        described_class.new(
          suggestion_id: 1,
          accepted_change_ids: [1],
          change_overrides: {
            "1" => nil,
          },
        )
      expect(contract).not_to be_valid
      expect(contract.errors[:base]).to be_present
    end
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:suggest_group, :group)
    fab!(:review_group, :group)
    fab!(:category)
    fab!(:suggester) { Fabricate(:user, groups: [suggest_group]) }
    fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
    fab!(:outsider, :user)
    fab!(:topic) { Fabricate(:topic, category: category) }
    fab!(:post) do
      Fabricate(:post, topic: topic, post_number: 1, raw: "Line one\nLine two\nLine three\n")
    end
    fab!(:suggestion) do
      Fabricate(
        :suggested_edit_with_changes,
        post: post,
        user: suggester,
        raw_suggestion: "Line one\nLine TWO\nLine three\n",
        base_post_version: post.version,
      )
    end

    let(:params) { { suggestion_id:, accepted_change_ids: } }
    let(:dependencies) { { guardian: acting_user.guardian } }
    let(:acting_user) { reviewer }
    let(:suggestion_id) { suggestion.id }
    let(:accepted_change_ids) { suggestion.edit_changes.pluck(:id) }

    before do
      SiteSetting.suggested_edits_enabled = true
      SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
      SiteSetting.suggested_edits_review_groups = review_group.id.to_s
      SiteSetting.suggested_edits_included_categories = category.id.to_s
    end

    context "when contract is invalid" do
      let(:suggestion_id) { nil }

      it { is_expected.to fail_a_contract }
    end

    context "when suggestion is not found" do
      let(:suggestion_id) { 0 }

      it { is_expected.to fail_to_find_a_model(:suggested_edit) }
    end

    context "when user cannot review suggestions" do
      let(:acting_user) { outsider }

      it { is_expected.to fail_a_policy(:can_apply_suggested_edit) }
    end

    context "when the post is staff-locked and the reviewer is a moderator" do
      fab!(:acting_user) { Fabricate(:moderator, groups: [review_group]) }

      before { post.update!(locked_by_id: acting_user.id) }

      it { is_expected.to run_successfully }
    end

    context "when no accepted changes are selected" do
      let(:accepted_change_ids) { [] }

      it { is_expected.to fail_a_contract }
    end

    context "when accepted_change_ids includes unknown ids" do
      let(:accepted_change_ids) { suggestion.edit_changes.pluck(:id) + [999_999] }

      it { is_expected.to fail_to_find_a_model(:accepted_changes) }
    end

    context "when suggestion is stale" do
      before { post.update_column(:version, post.version + 1) }

      it "marks suggestion as stale and tells reviewers and the suggester" do
        messages = MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") { result }

        expect(result).to fail_a_policy(:suggestion_is_current)
        expect(suggestion.reload).to be_stale
        review_message = messages.find { it.data[:type] == "suggested_edits_changed" }
        resolved_message = messages.find { it.data[:type] == "suggested_edit_resolved" }
        expect(review_message.data[:pending_count]).to eq(0)
        expect(resolved_message.data[:suggestion_id]).to eq(suggestion.id)
        expect(resolved_message.user_ids).to eq([suggester.id])
      end
    end

    context "when an insertion no longer lines up with the post" do
      before do
        suggestion.edit_changes.destroy_all
        suggestion.update!(raw_suggestion: "Line one\nNew line\nLine two\nLine three\n")
        Fabricate(
          :suggested_edit_change,
          suggested_edit: suggestion,
          start_offset: "Line one\n".length,
          before_text: "",
          after_text: "New line\n",
        )
        post.update_columns(raw: "A longer line one\nLine two\nLine three\n")
        suggestion.reload
      end

      it "leaves the post alone and marks the suggestion stale" do
        expect { result }.not_to change { post.reload.raw }
        expect(result).to fail_a_policy(:suggestion_is_current)
        expect(suggestion.reload).to be_stale
      end
    end

    context "when suggestion is no longer pending" do
      before { suggestion.update!(status: :dismissed) }

      it { is_expected.to fail_a_policy(:suggestion_is_pending) }
    end

    context "when the suggester has since been silenced" do
      before { suggester.update!(silenced_till: 1.day.from_now) }

      it "rejects the suggestion as written" do
        expect { result }.not_to change { post.reload.raw }
        expect(result).to fail_a_step(:apply_changes)
        expect(suggestion.reload).to be_pending
      end

      it "allows a reworded edit attributed to the reviewer" do
        params[:change_overrides] = { accepted_change_ids.first.to_s => "Line CUSTOM\n" }

        expect(result).to run_successfully
        expect(post.reload.last_editor_id).to eq(reviewer.id)
      end
    end

    context "when something changes between the checks and the edit" do
      def before_revising
        allow(SuggestedEdits::Action::ApplyChanges).to receive(
          :call,
        ).and_wrap_original do |original, **options|
          yield
          original.call(**options)
        end
      end

      def expect_nothing_applied
        events =
          DiscourseEvent.track_events(:post_edited) do
            expect { result }.not_to change { post.reload.raw }
          end

        expect(result).to fail_a_step(:apply_changes)
        expect(events).to be_empty
      end

      it "does not apply a suggestion that was withdrawn" do
        before_revising { SuggestedEdit.find(suggestion.id).withdrawn! }

        expect_nothing_applied
        expect(suggestion.reload).to be_withdrawn
      end

      it "does not credit a suggester silenced during review" do
        before_revising { suggester.update!(silenced_till: 1.day.from_now) }

        expect_nothing_applied
        expect(suggestion.reload).to be_pending
      end

      it "does not apply a suggestion that was revised" do
        before_revising { SuggestedEdit.find(suggestion.id).touch }

        expect_nothing_applied
        expect(suggestion.reload).to be_pending
      end

      it "does not edit a post that staff locked" do
        before_revising do
          Post.where(id: post.id).update_all(locked_by_id: Discourse.system_user.id)
        end

        expect_nothing_applied
        expect(suggestion.reload).to be_pending
      end

      it "does not reuse the version of a title edit" do
        before_revising do
          version = post.version + 1
          Post.where(id: post.id).update_all(version:)
          Fabricate(:post_revision, post: post, number: version)
        end

        expect_nothing_applied
        expect(post.revisions.count).to eq(1)
      end

      it "does not overwrite another edit" do
        before_revising { Post.where(id: post.id).update_all(raw: "Rewritten meanwhile") }

        events = DiscourseEvent.track_events(:post_edited) { result }

        expect(result).to fail_a_step(:apply_changes)
        expect(events).to be_empty
        expect(post.reload.raw).to eq("Rewritten meanwhile")
        expect(suggestion.reload).to be_pending
      end
    end

    context "when revising only normalizes whitespace" do
      before do
        post.update_columns(raw: "Line one two three")
        suggestion.update!(raw_suggestion: "Line\u00A0one two three")
        suggestion.replace_changes!
      end

      it "explains that nothing would change" do
        post.update_columns(
          edit_reason: I18n.t("suggested_edits.applied_reason", username: reviewer.username),
        )

        expect(result).to fail_a_step(:apply_changes)
        expect(result["result.step.apply_changes"].error).to eq(
          I18n.t("suggested_edits.errors.no_changes"),
        )
      end
    end

    context "when the topic is in slow mode" do
      before do
        topic.update!(slow_mode_seconds: 600)
        post.update_columns(last_version_at: 1.day.ago)
      end

      it { is_expected.to fail_a_step(:apply_changes) }

      context "when the reviewer is exempt from it" do
        let(:acting_user) { Fabricate(:admin) }

        it { is_expected.to run_successfully }
      end
    end

    context "when the reviewer has reached the daily edit limit" do
      before do
        RateLimiter.enable
        SiteSetting.max_edits_per_day = 1
        reviewer.update!(trust_level: TrustLevel[1])
        EditRateLimiter.new(reviewer).performed!
      end

      it "allows approval as written" do
        suggester.update!(trust_level: TrustLevel[1])
        EditRateLimiter.new(suggester).performed!

        expect(result).to run_successfully
      end

      it "blocks a reworded edit" do
        params[:change_overrides] = { accepted_change_ids.first.to_s => "Line CUSTOM\n" }

        expect { result }.to raise_error(RateLimiter::LimitExceeded)
        expect(suggestion.reload).to be_pending
        expect(post.reload.raw).to eq("Line one\nLine two\nLine three\n")
      end
    end

    context "when everything is valid" do
      let(:messages) { MessageBus.track_publish("/suggested-edits/topic/#{topic.id}") { result } }

      it "applies the selected changes, credits both users and publishes the updates" do
        messages

        expect(result).to run_successfully
        expect(post.reload).to have_attributes(
          raw: "Line one\nLine TWO\nLine three",
          last_editor_id: suggester.id,
          edit_reason: I18n.t("suggested_edits.applied_reason", username: reviewer.username),
        )
        expect(suggestion.reload).to have_attributes(
          status: "applied",
          applied_by_id: reviewer.id,
          applied_at: be_present,
        )
        expect(messages.map(&:data)).to contain_exactly(
          { type: "suggested_edits_changed", pending_count: 0 },
          { type: "suggested_edit_resolved", suggestion_id: suggestion.id },
        )
      end

      it "preserves the suggester's reply draft and attachments" do
        upload = Fabricate(:upload, user: suggester)
        data = { reply: "Draft reply ![image](#{upload.short_url})" }.to_json
        Draft.set(suggester, topic.draft_key, 0, data)

        expect(result).to run_successfully
        expect(Draft.get(suggester, topic.draft_key, 0)).to eq(data)
        draft = Draft.find_by!(user: suggester, draft_key: topic.draft_key)
        expect(draft.upload_references.pluck(:upload_id)).to eq([upload.id])
      end

      it "links accepted uploads to the post and releases both applied and stale references" do
        SiteSetting.embedded_media_post_allowed_groups = suggest_group.id.to_s
        SiteSetting.skip_review_media_groups = suggest_group.id.to_s
        accepted = Fabricate(:upload, user: suggester)
        other = Fabricate(:upload)
        suggestion.update!(raw_suggestion: "#{post.raw}\n![lake|690x388](#{accepted.short_url})")
        suggestion.replace_changes!
        competing = Fabricate(:suggested_edit, post:, raw_suggestion: "![hill](#{other.short_url})")

        expect(result).to run_successfully
        expect(post.upload_references.pluck(:upload_id)).to eq([accepted.id])
        expect(UploadReference.where(target: [suggestion, competing])).to be_empty
      end

      it "locks the post before the suggestion" do
        locks = track_sql_queries { result }.grep(/FOR UPDATE/).map { |sql| sql[/FROM "(\w+)"/, 1] }

        expect(locks.first(2)).to eq(%w[posts suggested_edits])
      end

      it "publishes the edit only once it is saved" do
        open_transactions = SuggestedEdit.connection.open_transactions
        during_event = nil
        handler = ->(*) { during_event = SuggestedEdit.connection.open_transactions }
        DiscourseEvent.on(:post_edited, &handler)

        result

        expect(during_event).to eq(open_transactions)
      ensure
        DiscourseEvent.off(:post_edited, &handler)
      end

      it "marks the post's other pending suggestions stale and tells their authors" do
        others =
          Array.new(2) do
            Fabricate(
              :suggested_edit_with_changes,
              post: post,
              raw_suggestion: "Line one\nLine two\nLine 3\n",
            )
          end
        withdrawn_suggestion = Fabricate(:suggested_edit, post: post, status: :withdrawn)
        unrelated_suggestion = Fabricate(:suggested_edit)

        resolved =
          messages
            .select { it.data[:type] == "suggested_edit_resolved" }
            .to_h { [it.data[:suggestion_id], it.user_ids] }

        expect(others.map { it.reload.status }).to eq(%w[stale stale])
        expect(withdrawn_suggestion.reload).to be_withdrawn
        expect(unrelated_suggestion.reload).to be_pending
        expect(resolved).to eq([suggestion, *others].to_h { [it.id, [it.user_id]] })
      end
    end

    context "with a wiki first post" do
      before { post.update!(wiki: true) }

      context "when suggested_edits_silent_accept is enabled" do
        before { SiteSetting.suggested_edits_silent_accept = true }

        it "does not bump the topic" do
          original_bumped_at = topic.bumped_at
          freeze_time 1.hour.from_now
          expect(result).to run_successfully
          expect(topic.reload.bumped_at).to eq_time(original_bumped_at)
        end
      end

      context "when suggested_edits_silent_accept is disabled" do
        before { SiteSetting.suggested_edits_silent_accept = false }

        it "bumps the topic" do
          original_bumped_at = topic.bumped_at
          freeze_time 1.hour.from_now
          result
          expect(topic.reload.bumped_at).not_to eq_time(original_bumped_at)
        end
      end
    end

    context "with change_overrides" do
      let(:params) { { suggestion_id:, accepted_change_ids:, change_overrides: } }

      context "when overriding an accepted change" do
        let(:change_overrides) { { suggestion.edit_changes.first.id.to_s => "Line CUSTOM\n" } }

        it "preserves the reviewer's reply draft" do
          data = { reply: "My pending reply" }.to_json
          Draft.set(reviewer, topic.draft_key, 0, data)

          expect(result).to run_successfully
          expect(Draft.get(reviewer, topic.draft_key, 0)).to eq(data)
        end

        it "applies the new text and attributes it to the reviewer, crediting the suggester" do
          expect(result).to run_successfully
          expect(post.reload).to have_attributes(
            raw: "Line one\nLine CUSTOM\nLine three",
            last_editor_id: reviewer.id,
            edit_reason:
              I18n.t("suggested_edits.applied_reworded_reason", username: suggester.username),
          )
          expect(suggestion.edit_changes.first.reload.after_text).to eq("Line TWO\n")
        end

        it "holds the new text to the reviewer's posting limits, not the suggester's" do
          SiteSetting.newuser_max_links = 0
          suggester.update!(admin: true)
          reviewer.update!(trust_level: TrustLevel[0])
          change_overrides.transform_values! { "See https://example.com/page\n" }

          expect { result }.not_to change { post.reload.raw }
          expect(result).to fail_a_step(:apply_changes)
        end
      end

      context "when overriding with the original text" do
        let(:change_overrides) { { suggestion.edit_changes.first.id.to_s => "Line two\n" } }

        it "leaves the post and suggestion untouched" do
          expect { result }.not_to change { post.reload.version }
          expect(result).to fail_a_policy(:post_would_change)
          expect(suggestion.reload).to be_pending
        end
      end

      context "when the post author can no longer edit the post" do
        let(:acting_user) { post.user }
        let(:change_overrides) { { suggestion.edit_changes.first.id.to_s => "Line CUSTOM\n" } }

        before do
          SiteSetting.post_edit_time_limit = 1
          post.update_columns(created_at: 1.day.ago)
        end

        it { is_expected.to fail_a_policy(:can_reword_changes) }

        it "still lets them approve the suggestion as written" do
          params.delete(:change_overrides)
          expect(result).to run_successfully
        end
      end

      context "when overriding with an empty string" do
        let(:change_overrides) { { suggestion.edit_changes.first.id.to_s => "" } }

        it "applies the empty string, effectively deleting the original text" do
          expect { result }.to change { post.reload.raw }.to("Line one\nLine three")
        end
      end

      context "when override targets a non-accepted change id" do
        fab!(:multi_post) { Fabricate(:post, raw: "Alpha\nMiddle\nBravo\n") }
        fab!(:multi_suggestion) do
          Fabricate(
            :suggested_edit_with_changes,
            post: multi_post,
            user: suggester,
            raw_suggestion: "ALPHA\nMiddle\nBRAVO\n",
            base_post_version: multi_post.version,
          )
        end

        let(:suggestion_id) { multi_suggestion.id }
        let(:first_change) { multi_suggestion.edit_changes.order(:position).first }
        let(:second_change) { multi_suggestion.edit_changes.order(:position).second }
        let(:accepted_change_ids) { [first_change.id] }
        let(:change_overrides) { { second_change.id.to_s => "SHOULD NOT APPEAR" } }

        it "ignores overrides for change ids that are not accepted" do
          expect { result }.to change { multi_post.reload.raw }.to("ALPHA\nMiddle\nBravo")
        end
      end
    end
  end
end
