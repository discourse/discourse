# frozen_string_literal: true

RSpec.describe "Discourse Workflows - Executions" do
  fab!(:admin)
  fab!(:workflow) { Fabricate(:discourse_workflows_workflow, created_by: admin) }

  let(:executions_page) { PageObjects::Pages::DiscourseWorkflows::Executions.new }

  before { sign_in(admin) }

  # parity: plugin-workflows.executions.lists-execution-status-links-detail
  it "lists execution status and links to the detail view and workflow" do
    execution = Fabricate(:discourse_workflows_completed_execution, workflow: workflow)

    executions_page.visit_index
    expect(executions_page).to have_execution_with_status("success")

    executions_page.open_execution(execution.id)

    expect(page).to have_current_path(
      "/admin/plugins/discourse-workflows/workflows/#{workflow.id}/executions/#{execution.id}",
    )
    expect(executions_page).to have_detail

    page.go_back
    expect(page).to have_current_path("/admin/plugins/discourse-workflows/executions")
    executions_page.open_workflow(workflow.name)

    expect(page).to have_current_path("/admin/plugins/discourse-workflows/workflows/#{workflow.id}")
  end

  # parity: plugin-workflows.executions.opens-execution-clicking-anywhere-row
  it "opens the execution when clicking anywhere on its row" do
    execution = Fabricate(:discourse_workflows_completed_execution, workflow: workflow)

    executions_page.visit_index.click_row(execution.id)

    expect(page).to have_current_path(
      "/admin/plugins/discourse-workflows/workflows/#{workflow.id}/executions/#{execution.id}",
    )
  end

  # parity: plugin-workflows.executions.keeps-row-checkboxes-selectable-bulk
  it "keeps row checkboxes selectable in bulk mode" do
    execution = Fabricate(:discourse_workflows_completed_execution, workflow: workflow)

    executions_page.visit_index.enable_bulk_select.select_row(execution.id)

    expect(executions_page).to have_delete_selected_button
    expect(page).to have_current_path("/admin/plugins/discourse-workflows/executions")
  end

  # parity: plugin-workflows.executions.execution-detail-view-steps
  it "shows the execution detail view with steps" do
    execution = Fabricate(:discourse_workflows_completed_execution, workflow: workflow)
    Fabricate(
      :discourse_workflows_execution_data_with_steps,
      execution: execution,
      node_name: "Manual Trigger",
      node_type: "trigger:manual",
      step_status: "success",
    )

    executions_page.visit_detail(workflow.id, execution.id)

    expect(executions_page).to have_detail
    expect(executions_page).to have_step("Manual Trigger")
  end
end
