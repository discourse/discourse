# frozen_string_literal: true

RSpec.describe "Workflow Expression Editor" do
  fab!(:admin)
  fab!(:workflow) do
    graph =
      build_workflow_graph do |g|
        g.node "trigger-1", "trigger:topic_created", name: "Topic created"
        g.node "post-1", "action:post", name: "Create post", parameters: { "operation" => "create" }
        g.chain "trigger-1", "post-1"
      end
    Fabricate(:discourse_workflows_workflow, created_by: admin, **graph)
  end

  let(:editor_page) { PageObjects::Pages::DiscourseWorkflows::WorkflowEditor.new }
  let(:expression_editor) { PageObjects::Pages::DiscourseWorkflows::ExpressionEditor.new }

  before do
    sign_in(admin)
    editor_page.visit(workflow.id)
    editor_page.double_click_node(1)
    expression_editor.switch_to_expression_mode
  end

  it "shows the CodeMirror editor in expression mode" do
    expect(expression_editor).to have_expression_editor
  end

  it "shows dollar variable completions on Ctrl+Space" do
    expression_editor.type_in_editor("{{ ")
    expression_editor.trigger_autocomplete

    expect(expression_editor).to have_autocomplete_dropdown
    expect(expression_editor).to have_autocomplete_option("$json")
    expect(expression_editor).to have_autocomplete_option("$execution")
    expect(expression_editor).to have_autocomplete_option("$vars")
  end

  it "shows completions when typing $ inside expression braces" do
    expression_editor.type_in_editor("{{ $")

    expect(expression_editor).to have_autocomplete_dropdown
    expect(expression_editor).to have_autocomplete_option("$json")
    expect(expression_editor).to have_autocomplete_option("$vars")
  end

  it "auto-closes {{ }} and triggers completions" do
    expression_editor.type_in_editor("{{")

    expect(expression_editor).to have_autocomplete_dropdown
  end

  it "shows global completions for Math, JSON, etc." do
    expression_editor.type_in_editor("{{ Ma")

    expect(expression_editor).to have_autocomplete_dropdown
    expect(expression_editor).to have_autocomplete_option("Math")
  end

  it "shows field completions after $execution." do
    expression_editor.type_in_editor("{{ $execution.")

    expect(expression_editor).to have_autocomplete_dropdown
    expect(expression_editor).to have_autocomplete_option("id")
    expect(expression_editor).to have_autocomplete_option("workflow_id")
  end

  it "shows static method completions for global objects" do
    expression_editor.type_in_editor("{{ Object.")

    expect(expression_editor).to have_autocomplete_dropdown
    expect(expression_editor).to have_autocomplete_option("keys")
    expect(expression_editor).to have_autocomplete_option("values")
  end

  it "highlights closed braces and marks unclosed expressions as errors" do
    expression_editor.type_in_editor("{{ $json.title")
    expect(expression_editor).to have_syntax_highlight("cm-wf-brace")
    expect(expression_editor).to have_no_syntax_error

    # A non-reference expression stays raw so backspace can remove just the braces.
    expression_editor.clear_editor.type_in_editor("{{ foo.bar")
    expression_editor.move_cursor_and_delete(3, 2)
    expect(expression_editor).to have_syntax_error
  end

  it "updates the field as the user types and previews plain text" do
    expression_editor.type_in_editor("Hello world")
    expect(expression_editor.editor_text).to include("Hello world")
    expect(expression_editor).to have_expression_preview
    expect(expression_editor).to have_expression_preview_plaintext("Hello world")
  end

  it "shows a tooltip when hovering over a dollar variable" do
    # An expression that stays raw (not a pill) so the $json token is present
    # to hover; a bare reference would render as a pill.
    expression_editor.type_in_editor("{{ $json + 1 }}")
    expression_editor.hover_variable("$json")

    expect(expression_editor).to have_hover_tooltip
    expect(expression_editor.hover_tooltip_text).to include("current input item")
  end

  it "previews resolved expressions, invalid JavaScript and missing function calls" do
    expression_editor.type_in_editor("{{ $current_user.username }}")
    expect(expression_editor).to have_expression_preview
    expect(expression_editor).to have_expression_preview_result("valid", text: admin.username)

    expression_editor.clear_editor.type_in_editor("{{ $vars. }}")
    expect(expression_editor).to have_expression_preview
    expect(expression_editor).to have_expression_preview_result(
      "invalid",
      text: "Invalid JavaScript",
    )

    expression_editor.clear_editor.type_in_editor("{{ $current_user.username.includes }}")
    expect(expression_editor).to have_expression_preview
    expect(expression_editor).to have_expression_preview_result(
      "warning",
      text: "Missing function call",
    )
  end

  it "highlights invalid expressions in the editor with red background" do
    # A raw (non-pill) trailing-dot expression; a $-reference would render as
    # a pill and carry its own invalid styling instead.
    expression_editor.type_in_editor("{{ foo. }}")

    expect(page).to have_css(".cm-wf-invalid-expression", wait: 10)
  end

  context "with workflow variables" do
    fab!(:variable) { Fabricate(:discourse_workflows_variable, key: "API_KEY", value: "secret123") }

    it "shows $vars in completions" do
      expression_editor.type_in_editor("{{ $v")

      expect(expression_editor).to have_autocomplete_dropdown
      expect(expression_editor).to have_autocomplete_option("$vars")
    end
  end
end
