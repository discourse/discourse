# frozen_string_literal: true

RSpec.describe Jobs::ReviewableSuggestionsBackfill do
  fab!(:decision_model)
  fab!(:author, :user)
  fab!(:category)

  before do
    enable_current_plugin
    SiteSetting.ai_reviewable_action_suggestions_enabled = true
    SiteSetting.ai_reviewable_action_decision_model = decision_model.id.to_s
  end

  def queue_post(created_at:, status: Reviewable.statuses[:pending])
    Fabricate(
      :reviewable_queued_post_topic,
      created_at:,
      status:,
      created_by: Discourse.system_user,
      target_created_by: author,
      category:,
    )
  end

  def with_approval(&block)
    DiscourseAi::Decisions.with_canned_answers(
      issue: false,
      other_concern: false,
      action: "approve_post",
      &block
    )
  end

  describe "#execute" do
    it "does nothing when the plugin, feature, or decision model is disabled" do
      queue_post(created_at: 1.day.ago)

      with_approval do |canned|
        SiteSetting.discourse_ai_enabled = false
        described_class.new.execute({})

        SiteSetting.discourse_ai_enabled = true
        SiteSetting.ai_reviewable_action_suggestions_enabled = false
        described_class.new.execute({})

        SiteSetting.ai_reviewable_action_suggestions_enabled = true
        SiteSetting.ai_reviewable_action_decision_model = ""
        described_class.new.execute({})

        expect(canned.calls).to be_empty
      end

      expect(AiReviewableSuggestion.count).to eq(0)
    end

    it "backfills pending reviewables newest-first in BATCH_SIZE chunks and skips handled or evaluated items" do
      older = queue_post(created_at: 3.days.ago)
      newer = queue_post(created_at: 1.day.ago)
      approved = queue_post(created_at: 2.days.ago, status: Reviewable.statuses[:approved])
      already_suggested = queue_post(created_at: 4.hours.ago)
      already_refused = queue_post(created_at: 2.hours.ago)

      AiReviewableSuggestion.create!(
        reviewable: already_suggested,
        decision_model:,
        action_name: "approve_post",
        confidence: 0.95,
      )
      AiReviewableSuggestion.create!(
        reviewable: already_refused,
        decision_model:,
        action_name: nil,
        confidence: nil,
      )

      stub_const(described_class, :BATCH_SIZE, 1) do
        with_approval do |canned|
          described_class.new.execute({})
          expect(newer.reload.ai_reviewable_suggestion).to be_present
          expect(older.reload.ai_reviewable_suggestion).to be_nil

          described_class.new.execute({})
          expect(older.reload.ai_reviewable_suggestion).to be_present
          expect(canned.calls.map { |call| call[:state].dig(:item, "raw") }).to eq(
            [newer.payload["raw"], older.payload["raw"]],
          )
        end
      end

      expect(approved.reload.ai_reviewable_suggestion).to be_nil
    end

    it "stops when credits are exhausted before starting or mid-batch" do
      seeded_model = Fabricate(:decision_model, id: -1)
      allocation =
        Fabricate(
          :decision_model_credit_allocation,
          decision_model: seeded_model,
          daily_credits: 100,
          daily_used: 100,
        )
      SiteSetting.ai_reviewable_action_decision_model = seeded_model.id.to_s

      first_item = queue_post(created_at: 2.days.ago)
      second_item = queue_post(created_at: 1.day.ago)

      with_approval do |canned|
        described_class.new.execute({})
        expect(canned.calls).to be_empty
      end

      allocation.update!(daily_credits: 100)
      DecisionModelCreditDailyUsage.where(decision_model: seeded_model).delete_all

      Jobs::SuggestReviewableAction
        .any_instance
        .stubs(:execute)
        .with(reviewable_id: second_item.id)
        .raises(DiscourseAi::Decisions::CreditLimitExceeded.new("limit exceeded", allocation:))

      described_class.new.execute({})

      expect(first_item.reload.ai_reviewable_suggestion).to be_nil
      expect(second_item.reload.ai_reviewable_suggestion).to be_nil
    end

    it "continues past isolated failures, aborts after MAX_CONSECUTIVE_FAILURES, backs off failing items, and refreshes stale suggestions" do
      stale = queue_post(created_at: 5.days.ago)
      third_fail = queue_post(created_at: 4.days.ago)
      second_fail = queue_post(created_at: 3.days.ago)
      succeeds = queue_post(created_at: 2.days.ago)
      first_fail = queue_post(created_at: 1.day.ago)

      AiReviewableSuggestion.create!(
        reviewable: stale,
        decision_model:,
        action_name: "approve_post",
        confidence: 0.95,
        reviewable_version: stale.version - 1,
      )

      error = DiscourseAi::Decisions::RequestFailed.new("temporary failure", retryable: false)

      stub_const(described_class, :MAX_CONSECUTIVE_FAILURES, 2) do
        with_approval do |canned|
          attempt = 0
          canned.define_singleton_method(:decide) do |**args|
            attempt += 1
            raise error if [1, 3, 4].include?(attempt)
            super(**args)
          end
          described_class.new.execute({})
        end
      end

      expect(first_fail.reload.ai_reviewable_suggestion).to be_nil
      expect(succeeds.reload.ai_reviewable_suggestion).to be_present
      expect(second_fail.reload.ai_reviewable_suggestion).to be_nil
      expect(third_fail.reload.ai_reviewable_suggestion).to be_nil
      expect(stale.reload.ai_reviewable_suggestion.reviewable_version).to eq(stale.version - 1)

      with_approval do |canned|
        described_class.new.execute({})
        expect(canned.calls.size).to eq(1)
      end

      expect(stale.reload.ai_reviewable_suggestion.reviewable_version).to eq(stale.version)
      expect(first_fail.reload.ai_reviewable_suggestion).to be_nil
    end

    it "prevents duplicate unavailable scans and preserves failed suggestions" do
      Jobs.run_later!
      admin = Fabricate(:admin)
      first, second =
        2.times.map do
          AiReviewableSuggestion.create!(
            reviewable: queue_post(created_at: 1.day.ago),
            decision_model:,
            action_name: "obsolete",
            confidence: 0.99,
          )
        end
      expect do
        2.times { described_class.request_scan!(rescan_by: admin, unavailable: true) }
      end.to change { described_class.jobs.size }.by(1)
      job_args = described_class.jobs.last["args"].sole.symbolize_keys
      expect(described_class.rescanning_unavailable?).to be(true)

      DiscourseAi::Decisions.with_canned_answers(
        issue: 0.5,
        other_concern: false,
        action: "approve_post",
      ) do |canned|
        attempts = 0
        canned.define_singleton_method(:decide) do |**args|
          attempts += 1
          if attempts == 2
            raise DiscourseAi::Decisions::RequestFailed.new("temporary failure", retryable: false)
          end
          super(**args)
        end
        described_class.new.execute(job_args)
        expect(attempts).to eq(2)
      end

      replacement = first.reviewable.reload.ai_reviewable_suggestion
      expect(described_class.rescanning_unavailable?).to be(false)
      expect(replacement.assessment[:outcome]).to eq("uncertain")
      expect(second.reviewable.reload.ai_reviewable_suggestion).to eq(second)

      queue = DiscourseAi::AiModeration::ReviewQueue
      expect(queue.unavailable_summary(admin.guardian)).to include(
        unavailable: 0,
        unavailable_deferred: 1,
        unavailable_retry_after: be_between(1, 600),
      )

      freeze_time 10.minutes.from_now
      expect(queue.unavailable_summary(admin.guardian)).to include(
        unavailable: 1,
        unavailable_deferred: 0,
        unavailable_retry_after: nil,
      )
    end

    it "supports pause/resume and bounded continuation via request_scan!" do
      first = queue_post(created_at: 2.days.ago)
      second = queue_post(created_at: 1.day.ago)

      described_class.paused = true
      expect(described_class.paused?).to be(true)
      with_approval do |canned|
        described_class.new.execute({})
        expect(canned.calls).to be_empty
      end

      Jobs.run_later!
      expect { described_class.request_scan! }.to change { described_class.jobs.size }.by(1)
      expect(described_class.paused?).to be(false)

      stub_const(described_class, :BATCH_SIZE, 1) do
        with_approval do
          expect { described_class.new.execute({}) }.to change { described_class.jobs.size }.by(1)
          expect(second.reload.ai_reviewable_suggestion).to be_present
          expect(first.reload.ai_reviewable_suggestion).to be_nil
        end
      end
    end
  end
end
