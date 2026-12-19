# frozen_string_literal: true

RSpec.describe "Workflows' Overview" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def summary(viewer = admin)
    viewer ? sign_in(viewer) : sign_out
    get "/admin/feature-summaries/workflows.json"
    response.status == 200 ? response.parsed_body : response.status
  end

  context "when the new admin navigation is on" do
    before { SiteSetting.admin_new_navigation = true }

    it "counts workflows and the last 7 days of executions" do
      freeze_time
      SiteSetting.enable_discourse_workflows = true
      Fabricate(:discourse_workflows_completed_execution)
      Fabricate(:discourse_workflows_error_execution)
      Fabricate(:discourse_workflows_error_execution, created_at: 8.days.ago)

      body = summary
      items = body.dig("numbers", 0, "items")
      tab_url = DiscourseWorkflows::AdminSummary::TAB_URL

      expect(body["status"]).to eq(
        "state" => "on",
        "label" => I18n.t("admin_feature_summaries.workflows.status.on"),
      )
      expect(body.dig("numbers", 0, "heading")).to eq(
        I18n.t("admin_feature_summaries.workflows.last_7_days"),
      )
      expect(items.pluck("value")).to eq(
        [DiscourseWorkflows::Workflow.count, 2, 1, "50.0%", "3600.0s"],
      )
      expect(items.pluck("formatted").last(2)).to eq(%w[50.0% 3600.0s])
      expect(items.pluck("url")).to eq(
        ["#{tab_url}/workflows", "#{tab_url}/executions", "#{tab_url}/executions", nil, nil],
      )
    end

    it "says when workflows are off" do
      SiteSetting.enable_discourse_workflows = false

      expect(summary["status"]).to eq(
        "state" => "off",
        "label" => I18n.t("admin_feature_summaries.workflows.status.off"),
      )
      expect(summary.dig("numbers", 0, "items").pluck("value").first(3)).to eq([0, 0, 0])
    end

    it "is for admins only" do
      expect(summary(moderator)).to eq(404)
      expect(summary(user)).to eq(404)
      expect(summary(nil)).to eq(404)
      expect(AdminFeatureSummaries.moderator_features).not_to include("workflows")
    end
  end

  context "when the new admin navigation is off" do
    before { SiteSetting.admin_new_navigation = false }

    it "has no Workflows summary" do
      [admin, moderator, user, nil].each { |viewer| expect(summary(viewer)).to eq(404) }
    end
  end
end
