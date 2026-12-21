# frozen_string_literal: true

RSpec.describe "Workflows' Overview" do
  fab!(:admin)

  def summary
    get "/admin/feature-summaries/workflow-list.json"
    response.parsed_body
  end

  before do
    SiteSetting.enable_discourse_workflows = true
    sign_in(admin)
  end

  it "counts workflows and the last 7 days of executions" do
    Fabricate(:discourse_workflows_execution, status: :error)

    expect(summary["status"]["state"]).to eq("on")
    items = summary.dig("numbers", 0, "items").first(3)
    expect(items.pluck("value")).to eq([DiscourseWorkflows::Workflow.count, 1, 1])
    expect(items.pluck("url")).to eq(
      %w[
        /admin/features/workflow-list/workflows
        /admin/features/workflow-executions/executions
        /admin/features/workflow-executions/executions
      ],
    )
  end
end
