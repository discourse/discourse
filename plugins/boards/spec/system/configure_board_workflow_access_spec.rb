# frozen_string_literal: true

RSpec.describe "Configure board access in a workflow" do
  fab!(:admin)
  fab!(:manager_group, :group)

  let(:editor) { PageObjects::Pages::DiscourseWorkflows::WorkflowEditor.new }
  let(:access_control) { PageObjects::Components::BoardsWorkflowAccessControl.new }
  let(:logged_in_group_id) { Group::AUTO_GROUPS[:logged_in_users] }

  before do
    SiteSetting.enable_discourse_workflows = true
    SiteSetting.boards_enabled = true
    SiteSetting.boards_manage_board_allowed_groups = manager_group.id.to_s
    sign_in(admin)
  end

  it "adds manager and viewer defaults to a board node and keeps column configuration separate" do
    graph = build_workflow_graph { |builder| builder.node("manual", "trigger:manual") }
    workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
    editor.visit(workflow.id)

    editor.click_add_node.select_node_type("action:create_board")
    editor.double_click_node(1)

    expect(access_control.row(type: "group", id: manager_group.id)).to have_permission("manage")
    expect(access_control.row(type: "group", id: logged_in_group_id)).to have_permission("view")

    editor.close_node_configurator
    editor.click_add_node.select_node_type("action:create_board_column")
    editor.double_click_node(2)

    expect(editor).to have_node_configurator(
      name: I18n.t("js.discourse_workflows.nodes.action:create_board_column"),
    )
    expect(access_control).to have_no_acl_field
  end

  it "uses a single manager grant when logged-in users can manage boards" do
    SiteSetting.boards_manage_board_allowed_groups = logged_in_group_id.to_s
    graph = build_workflow_graph { |builder| builder.node("manual", "trigger:manual") }
    workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
    editor.visit(workflow.id)

    editor.click_add_node.select_node_type("action:create_board")
    editor.double_click_node(1)

    expect(access_control.row(type: "group", id: logged_in_group_id)).to have_permission("manage")
    expect(access_control).to have_single_group_row(logged_in_group_id)
  end

  it "preserves explicit grants and saves changes using the board permission options" do
    anonymous_group_id = Group::AUTO_GROUPS[:anonymous_users]
    graph =
      build_workflow_graph do |builder|
        builder.node(
          "board",
          "action:create_board",
          parameters: {
            "name" => "Project board",
            "acl" => [
              { "type" => "group", "id" => logged_in_group_id, "permission" => "view" },
              { "type" => "group", "id" => anonymous_group_id, "permission" => "view" },
            ],
          },
        )
      end
    workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
    editor.visit_node(workflow, "board")

    expect(access_control).to have_mandatory_group(Group::AUTO_GROUPS[:admins])
    expect(access_control).to have_no_row(type: "group", id: manager_group.id)
    expect(access_control.row(type: "group", id: anonymous_group_id)).to have_available_permissions(
      "view",
      "remove",
    )
    page.send_keys(:escape)

    viewer = access_control.row(type: "group", id: logged_in_group_id)
    expect(viewer).to have_permission("view")
    viewer.select_permission("manage")
    access_control.fill_input_groups([manager_group.id])
    expect(access_control.input_group_permission).to have_available_permissions(
      "view",
      "edit",
      "manage",
    )
    access_control.input_group_permission.select_permission("manage")
    expect(editor).to have_saved_node_configuration

    page.refresh

    expect(viewer).to have_permission("manage")
    expect(access_control).to have_input_groups([manager_group.id])
    expect(access_control.input_group_permission).to have_permission("manage")
  end
end
