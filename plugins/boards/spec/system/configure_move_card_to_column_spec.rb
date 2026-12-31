# frozen_string_literal: true

RSpec.describe "Configure the Move card to column workflow action" do
  fab!(:admin)

  let(:editor) { PageObjects::Pages::DiscourseWorkflows::WorkflowEditor.new }
  let(:form) { PageObjects::Components::FormKit.new(".workflows-configurator-form") }

  before do
    SiteSetting.enable_discourse_workflows = true
    SiteSetting.boards_enabled = true
    sign_in(admin)
  end

  it "defaults to moving a topic and lets the editor switch to a card" do
    graph = build_workflow_graph { |builder| builder.node("manual", "trigger:manual") }
    workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
    editor.visit(workflow.id)
    editor.click_add_node.select_node_type("action:move_card_to_column")
    editor.double_click_node(1)

    expect(editor).to have_node_configurator(name: "Move card to column")
    expect(form.field("source_type").component).to have_select(selected: "Topic")
    expect(form).to have_field_with_name("topic_id")
    expect(form).to have_no_field_with_name("card_id")

    form.field("source_type").component.find("select").select("Card")

    expect(form).to have_field_with_name("card_id")
    expect(form).to have_no_field_with_name("topic_id")
  end

  it "shows the saved board and column names when the action is reopened" do
    board = Fabricate(:boards_board, created_by: admin, name: "Editorial")
    column = Fabricate(:boards_column, board:, title: "Review")
    graph =
      build_workflow_graph do |builder|
        builder.node(
          "move",
          "action:move_card_to_column",
          parameters: {
            "board_id" => board.id,
            "column_id" => column.id,
            "source_type" => "card",
            "card_id" => 123,
          },
        )
      end
    workflow = Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
    editor.visit_node(workflow, "move")

    expect(form.field("board_id").component).to have_css(".select-kit-header", text: board.name)
    expect(form.field("column_id").component).to have_css(".select-kit-header", text: column.title)
    expect(form).to have_field_with_name("card_id")
    expect(form).to have_no_field_with_name("topic_id")
  end
end
