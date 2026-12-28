# frozen_string_literal: true

RSpec.describe "Manage workflow variables" do
  fab!(:admin)
  fab!(:workflow) { Fabricate(:discourse_workflows_workflow, created_by: admin) }

  let(:variables_page) { PageObjects::Pages::DiscourseWorkflows::WorkflowVariables.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  before { sign_in(admin) }

  it "lets an admin add a variable with a value from the empty state" do
    variables_page.visit_index(workflow.id)
    variables_page.click_add_variable_empty_state

    variables_page.fill_in_key("priority")
    variables_page.fill_in_value("urgent")
    variables_page.submit

    expect(variables_page).to have_no_modal
    expect(variables_page).to have_variable("priority", value: "urgent")

    page.refresh
    expect(variables_page).to have_variable("priority", value: "urgent")
  end

  context "with an existing variable" do
    fab!(:variable) do
      Fabricate(
        :discourse_workflows_workflow_variable,
        workflow:,
        key: "limit",
        variable_type: "integer",
        value: "5",
      )
    end

    it "lets an admin change a variable's key, type and value" do
      variables_page.visit_index(workflow.id)
      variables_page.click_edit(variable)

      expect(variables_page).to have_key_value("limit")

      variables_page.fill_in_key("label")
      variables_page.select_type("string")
      variables_page.fill_in_value("five")
      variables_page.submit

      expect(variables_page).to have_no_modal
      expect(variables_page).to have_variable("label", value: "five")
      expect(variable.reload).to have_attributes(key: "label", variable_type: "string")
    end

    it "keeps a variable on cancel and deletes it after confirmation" do
      variables_page.visit_index(workflow.id)
      variables_page.click_delete(variable)
      dialog.click_no

      expect(variables_page).to have_variable("limit")

      variables_page.click_delete(variable)
      dialog.click_danger

      expect(variables_page).to have_add_variable_empty_state

      page.refresh
      expect(variables_page).to have_add_variable_empty_state
    end
  end
end
