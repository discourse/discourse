# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::Executor::ExecutionRateLimiter, type: :multisite do
  before { RateLimiter.enable }

  after { RateLimiter.disable }

  describe "#exceeded_limit_message" do
    it "isolates the global execution limit between sites" do
      SiteSetting.discourse_workflows_max_executions_per_minute = 2
      SiteSetting.discourse_workflows_max_executions_per_minute_per_workflow = 10

      default_workflow = Fabricate(:discourse_workflows_workflow, published: true)
      default_limiter = described_class.new(default_workflow)

      2.times { expect(default_limiter.exceeded_limit_message).to be_nil }
      expect(default_limiter.exceeded_limit_message).to eq(
        I18n.t("discourse_workflows.errors.rate_limited.global", count: 2),
      )

      test_multisite_connection("second") do
        second_workflow = Fabricate(:discourse_workflows_workflow, published: true)
        second_limiter = described_class.new(second_workflow)

        2.times { expect(second_limiter.exceeded_limit_message).to be_nil }
        expect(second_limiter.exceeded_limit_message).to eq(
          I18n.t("discourse_workflows.errors.rate_limited.global", count: 2),
        )
      end

      expect(default_limiter.exceeded_limit_message).to eq(
        I18n.t("discourse_workflows.errors.rate_limited.global", count: 2),
      )
    end

    it "isolates the per-workflow execution limit when sites share a workflow id" do
      SiteSetting.discourse_workflows_max_executions_per_minute = 10
      SiteSetting.discourse_workflows_max_executions_per_minute_per_workflow = 1

      default_workflow = Fabricate(:discourse_workflows_workflow, published: true)
      default_limiter = described_class.new(default_workflow)

      expect(default_limiter.exceeded_limit_message).to be_nil
      expect(default_limiter.exceeded_limit_message).to eq(
        I18n.t("discourse_workflows.errors.rate_limited.per_workflow", count: 1),
      )

      test_multisite_connection("second") do
        second_workflow =
          Fabricate(:discourse_workflows_workflow, id: default_workflow.id, published: true)
        second_limiter = described_class.new(second_workflow)

        expect(second_limiter.exceeded_limit_message).to be_nil
        expect(second_limiter.exceeded_limit_message).to eq(
          I18n.t("discourse_workflows.errors.rate_limited.per_workflow", count: 1),
        )
      end
    end
  end
end
