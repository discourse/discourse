# frozen_string_literal: true

RSpec.describe "Workflows page's stats" do
  fab!(:admin)

  def numbers
    get "/admin/feature-summaries/workflows.json"
    response.parsed_body["numbers"]
  end

  before do
    SiteSetting.enable_discourse_workflows = true
    sign_in(admin)
  end

  it "counts the last 7 days of executions" do
    Fabricate(:discourse_workflows_execution, status: :success)
    Fabricate(:discourse_workflows_execution, status: :error)
    Fabricate(:discourse_workflows_execution, status: :error, created_at: 8.days.ago)

    expect(numbers.dig(0, "items").pluck("value").first(3)).to eq([2, 1, "50.0%"])
  end

  it "has none while workflows are off" do
    SiteSetting.enable_discourse_workflows = false

    expect(numbers).to eq([])
  end
end
