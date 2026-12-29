# frozen_string_literal: true

RSpec.describe "Discourse Workflows" do
  with_select_controls(false)

  fab!(:admin)

  let(:workflows_page) { PageObjects::Pages::DiscourseWorkflows::Workflows.new }
  let(:editor_page) { PageObjects::Pages::DiscourseWorkflows::WorkflowEditor.new }

  before do
    SiteSetting.tagging_enabled = true
    sign_in(admin)
  end

  # parity: plugin-workflows.workflows.creates-workflow-switches-between-modifying
  # parity: plugin-workflows.workflows.creates-workflow-condition-node
  # parity: plugin-workflows.new.unsaved
  it "creates workflows with topic tag and condition nodes and switches tag modes" do
    topic = Fabricate(:topic)
    tag = Fabricate(:tag)

    workflows_page.visit_index.click_create_first_workflow
    expect(editor_page).to have_empty_state_add_node
    expect(page).to have_css(".admin-plugin-config-page__top-nav-item.active", text: "Workflows")
    expect(DiscourseWorkflows::Workflow.count).to eq(0)

    editor_page.edit_name("Close old topics")
    expect(page).to have_css(".workflows-show-nav")
    expect(editor_page).to have_name("Close old topics")

    editor_page.click_empty_state_add_node
    editor_page.select_node_type("trigger:topic_closed")
    editor_page.click_add_node
    editor_page.select_node_type("condition:if")

    workflows_page.visit_index
    expect(workflows_page).to have_workflow("Close old topics")

    editor_page.visit_new
    editor_page.click_empty_state_add_node
    editor_page.select_node_type("trigger:topic_closed")
    editor_page.click_add_node
    editor_page.select_node_type("action:topic_tags")
    editor_page.double_click_node(1)

    expect(editor_page).to have_combined_topic_tag_fields

    editor_page.set_tagged_topic(topic)
    editor_page.select_topic_tag_mode("replace")
    expect(editor_page).to have_replacement_topic_tag_fields
    editor_page.add_replacement_tag(tag)
    expect(editor_page).to have_saved_node_configuration

    page.refresh
    expect(editor_page).to have_replacement_topic_tag_fields
    expect(editor_page).to have_replacement_tag(tag)

    editor_page.select_topic_tag_mode("modify")
    expect(editor_page).to have_combined_topic_tag_fields

    editor_page.close_node_configurator

    workflows_page.visit_index
    expect(workflows_page).to have_workflow("My workflow")
  end

  context "with the new select controls" do
    with_select_controls(true)

    it "switches the topic tags node between modifying and replacing tags" do
      topic = Fabricate(:topic)

      editor_page.visit_new
      editor_page.click_empty_state_add_node
      editor_page.select_node_type("trigger:topic_closed")
      editor_page.click_add_node
      editor_page.select_node_type("action:topic_tags")
      editor_page.double_click_node(1)

      expect(editor_page).to have_combined_topic_tag_fields

      editor_page.set_tagged_topic(topic)
      editor_page.select_topic_tag_mode("replace")
      expect(editor_page).to have_replacement_topic_tag_fields

      editor_page.select_topic_tag_mode("modify")
      expect(editor_page).to have_combined_topic_tag_fields
    end
  end

  # parity: plugin-workflows.workflows.keeps-operation-expression-tag-picker
  # parity: plugin-workflows.workflows.upgrades-deprecated-node-latest-version
  # parity: plugin-workflows.workflows.scope-post-trigger-specific-topics
  it "preserves legacy topic tag fields, upgrades deprecated nodes, and scopes post triggers to topics" do
    topic = Fabricate(:post).topic
    tag = Fabricate(:tag)
    legacy_workflow =
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => "topic-tags",
            "type" => "action:topic_tags",
            "typeVersion" => "1.0",
            "name" => "Legacy topic tags",
            "parameters" => {
              "operation" => "={{ $json.operation }}",
              "topic_id" => topic.id.to_s,
              "tag_names" => [tag.name],
            },
          },
        ],
      )
    deprecated_workflow =
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => "post-edited",
            "type" => "trigger:post_edited",
            "typeVersion" => "1.0",
            "name" => "Post edited",
            "parameters" => {
            },
          },
        ],
      )
    post_trigger_workflow =
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => "post-created",
            "type" => "trigger:post_created",
            "typeVersion" => "1.0",
            "name" => "Post created",
            "parameters" => {
            },
          },
        ],
      )

    editor_page.visit_node(legacy_workflow, "topic-tags")
    expect(editor_page).to have_legacy_topic_tag_fields

    editor_page.visit_node(deprecated_workflow, "post-edited")
    find(".workflows-deprecation-notice__upgrade").click

    expect(editor_page).to have_node_configurator
    expect(page).to have_no_css(".workflows-deprecation-notice")
    expect(deprecated_workflow.reload.nodes.first["typeVersion"]).to eq("2.0")

    editor_page.visit_node(post_trigger_workflow, "post-created")
    editor_page.filter_by_topic(topic)
    expect(editor_page).to have_saved_node_configuration
    page.refresh
    expect(editor_page).to have_topic_filter(topic)
  end

  # parity: plugin-workflows.workflows.add-fixed-event-triggers-while
  it "lets an admin add fixed event triggers while keeping existing status filters editable" do
    category = Fabricate(:category)
    node_id = "existing-status"
    workflow =
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => node_id,
            "type" => "trigger:topic_status_changed",
            "typeVersion" => "1.0",
            "name" => "Topic status changed",
            "parameters" => {
              "statuses" => ["closed"],
            },
          },
        ],
      )

    editor_page.visit_node(workflow, node_id)
    expect(editor_page).to have_status_filter("Closed")
    editor_page.add_status_filter("reopened")
    expect(editor_page).to have_saved_node_configuration
    page.refresh
    expect(editor_page).to have_status_filter("Reopened")

    editor_page.close_node_configurator
    editor_page.click_add_node
    editor_page.select_node_type("trigger:topic_reopened")
    editor_page.double_click_node(1)
    editor_page.filter_topics_by_category(category)
    expect(editor_page).to have_saved_node_configuration
    page.refresh
    expect(editor_page).to have_node_configurator(name: "Topic reopened")
    expect(editor_page).to have_fixed_topic_filters(category)

    editor_page.close_node_configurator
    editor_page.click_add_node
    editor_page.select_node_type("trigger:reviewable_rejected")
    editor_page.double_click_node(2)
    editor_page.filter_reviewable_type("ReviewableQueuedPost")
    expect(editor_page).to have_saved_node_configuration
    page.refresh
    expect(editor_page).to have_node_configurator(name: "Review item rejected")
    expect(editor_page).to have_fixed_reviewable_filter("Reviewable queued post")
  end

  # parity: plugin-workflows.workflows.renders-failed-run-warning-icon
  # parity: plugin-workflows.workflows.opens-user-card-creator
  # parity: plugin-workflows.workflows.opens-workflow-edit-button
  # parity: plugin-workflows.workflows.deletes-workflow-row-menu
  it "shows failed-run warnings, opens creator cards, deletes workflows, and opens the editor" do
    creator = Fabricate(:user)
    failed_workflow = Fabricate(:discourse_workflows_workflow, name: "Failed", created_by: creator)
    recovered_workflow =
      Fabricate(:discourse_workflows_workflow, name: "Survivor", created_by: admin)
    doomed_workflow = Fabricate(:discourse_workflows_workflow, name: "Doomed", created_by: admin)
    user_card = PageObjects::Components::UserCard.new
    dialog = PageObjects::Components::Dialog.new

    Fabricate(
      :discourse_workflows_error_execution,
      workflow: failed_workflow,
      created_at: 1.hour.ago,
    )
    Fabricate(
      :discourse_workflows_error_execution,
      workflow: recovered_workflow,
      created_at: 2.hours.ago,
    )
    Fabricate(
      :discourse_workflows_completed_execution,
      workflow: recovered_workflow,
      created_at: 1.hour.ago,
    )

    workflows_page.visit_index

    expect(workflows_page).to have_failed_workflow(failed_workflow)
    expect(workflows_page).to have_workflow(recovered_workflow.name)
    expect(workflows_page).to have_no_failed_workflow(recovered_workflow)

    workflows_page.click_creator(failed_workflow)
    expect(user_card).to be_showing_user(creator.username)
    page.send_keys(:escape)

    workflows_page.click_delete(doomed_workflow)
    dialog.click_danger

    expect(workflows_page).to have_no_workflow("Doomed")
    expect(workflows_page).to have_workflow("Survivor")
    expect(DiscourseWorkflows::Workflow.exists?(doomed_workflow.id)).to eq(false)

    workflows_page.click_edit(recovered_workflow)
    expect(page).to have_current_path(
      "/admin/plugins/discourse-workflows/workflows/#{recovered_workflow.id}",
    )
  end

  context "with workflow tags" do
    fab!(:ops_workflow) do
      Fabricate(
        :discourse_workflows_workflow,
        name: "Ops workflow",
        created_by: admin,
        tags: %w[ops],
      )
    end
    fab!(:billing_workflow) do
      Fabricate(
        :discourse_workflows_workflow,
        name: "Billing workflow",
        created_by: admin,
        tags: %w[billing],
      )
    end

    # parity: plugin-workflows.workflows.filters-list-tag-row-chip
    # parity: plugin-workflows.workflows.adds-tag-editor-header-even
    it "filters by tag on the index and adds a header tag when core tagging is disabled" do
      workflows_page.visit_index

      expect(workflows_page).to have_workflow_tag(ops_workflow, "ops")
      expect(workflows_page).to have_workflow_tag(billing_workflow, "billing")

      workflows_page.click_workflow_tag(ops_workflow, "ops")
      expect(workflows_page).to have_workflow("Ops workflow")
      expect(workflows_page).to have_no_workflow("Billing workflow")
      expect(page.current_url).to include("tags=ops")

      workflows_page.reset_filters
      expect(workflows_page).to have_workflow("Billing workflow")

      workflows_page.filter_by_tag("billing")
      expect(workflows_page).to have_workflow("Billing workflow")
      expect(workflows_page).to have_no_workflow("Ops workflow")

      SiteSetting.tagging_enabled = false

      editor_page.visit(billing_workflow.id)
      editor_page.add_tag("urgent")

      expect(editor_page).to have_header_tag("urgent")
      expect(billing_workflow.reload.tags.map(&:name)).to eq(%w[billing urgent])

      workflows_page.visit_index
      expect(workflows_page).to have_workflow_tag(billing_workflow, "urgent")
    end
  end

  context "with a persisted workflow node" do
    fab!(:workflow) do
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => "trigger.1",
            "type" => "trigger:manual",
            "typeVersion" => "1.0",
            "name" => "Manual trigger",
            "position" => {
              "x" => 100,
              "y" => 100,
            },
            "parameters" => {
            },
            "credentials" => {
            },
          },
        ],
        connections: {
        },
      )
    end
    fab!(:unavailable_workflow) do
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        nodes: [
          {
            "id" => "unavailable-1",
            "type" => "action:disabled_plugin_node",
            "typeVersion" => "1.0",
            "name" => "Unavailable node",
            "position" => {
              "x" => 100,
              "y" => 100,
            },
            "parameters" => {
            },
            "credentials" => {
            },
          },
        ],
        connections: {
        },
      )
    end

    let(:node_id) { "trigger.1" }

    def count_workflow_updates
      count = 0
      subscriber =
        ActiveSupport::Notifications.subscribe("process_action.action_controller") do |*, payload|
          if payload[:controller] == "DiscourseWorkflows::WorkflowsController" &&
               payload[:action] == "update"
            count += 1
          end
        end
      begin
        yield
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end
      count
    end

    # parity: plugin-workflows.workflows.not-save-workflow-nothing-changed
    # parity: plugin-workflows.workflows.reopen-same-configured-node-after
    # parity: plugin-workflows.workflows.returns-workflow-linked-node-missing
    it "avoids saving unchanged nodes, reopens configured nodes across refresh, and handles missing or unavailable nodes" do
      updates =
        count_workflow_updates do
          editor_page.visit(workflow.id)
          expect(editor_page).to have_node_count(1)
          expect(editor_page).to have_workflow_path(workflow)

          editor_page.double_click_node(0)
          expect(editor_page).to have_node_configurator
          expect(editor_page).to have_node_path(workflow, node_id)

          editor_page.close_node_configurator
          expect(editor_page).to have_no_node_configurator
          expect(editor_page).to have_workflow_path(workflow)
        end

      expect(updates).to eq(0)

      editor_page.visit_node(workflow, node_id)

      expect(editor_page).to have_node_path(workflow, node_id)
      expect(editor_page).to have_node_configurator(name: "Manual trigger")

      editor_page.rename_configured_node("Refreshable manual trigger")
      expect(editor_page).to have_saved_node_configuration

      page.refresh

      expect(editor_page).to have_node_path(workflow, node_id)
      expect(editor_page).to have_node_configurator(name: "Refreshable manual trigger")

      editor_page.visit_node(workflow, "missing-node")

      expect(editor_page).to have_workflow_path(workflow)
      expect(editor_page).to have_no_node_configurator

      editor_page.visit_node(unavailable_workflow, "unavailable-1")

      expect(editor_page).to have_workflow_path(unavailable_workflow)
      expect(editor_page).to have_no_node_configurator
    end
  end

  it "keeps a template's plugin labels clear of its button on phones, in the new admin" do
    SiteSetting.admin_new_navigation = true

    resize_window(width: 390, height: 844) do
      visit("/admin/plugins/discourse-workflows/templates")
      expect(page).to have_css(".admin-feature-item .workflows-templates .d-table-badge")

      overlapping = page.evaluate_script(<<~JS)
        [...document.querySelectorAll(".workflows-templates .d-table__row")].flatMap((row) => {
          const button = row.querySelector(".--controls .btn").getBoundingClientRect();
          return [...row.querySelectorAll(".d-table-badge")]
            .filter((badge) => {
              const b = badge.getBoundingClientRect();
              return (
                b.right > button.left &&
                b.left < button.right &&
                b.bottom > button.top &&
                b.top < button.bottom
              );
            })
            .map((badge) => badge.textContent.trim());
        })
      JS

      expect(overlapping).to eq([])
    end
  end
end
