# frozen_string_literal: true

require "rails_helper"
require_relative "../../../discourse-workflows/spec/support/node_execution_helpers"

RSpec.describe DiscourseWorkflows::Nodes::Event::V1 do
  fab!(:admin)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.enable_discourse_workflows = true
    DiscourseWorkflows::WorkflowDependency.clear_cache!
  end

  def create_event_post(attributes: "", description: "Event description")
    post =
      PostCreator.create!(
        admin,
        title: "Workflow event integration",
        raw:
          "[event start=\"2030-04-24 14:15\" end=\"2030-04-24 15:15\" timezone=\"UTC\"#{attributes}]\n" \
            "#{description}\n" \
            "[/event]",
      )

    post.reload
    post.association(:event).reload
    post
  end

  def execute_event_action(post, operation)
    configuration = {
      "operation" => operation,
      "topic_id" => post.topic_id.to_s,
      "actor_username" => admin.username,
    }

    result = execute_node(configuration:)
    expect(result).to match_node_output_schema(described_class, configuration:)
    result
  end

  def post_edited_workflow_job_count
    Jobs::DiscourseWorkflows::ExecuteWorkflow.jobs.count do |job|
      job["args"].first["trigger_node_id"] == "post-edited-trigger"
    end
  end

  def publish_post_edited_workflow
    workflow =
      Fabricate(
        :discourse_workflows_workflow,
        created_by: admin,
        published: true,
        **build_workflow_graph { |graph| graph.node "post-edited-trigger", "trigger:post_edited" },
      )

    DiscourseWorkflows::WorkflowDependencyIndexer.call(workflow)
    workflow
  end

  it "closes an event through the real workflow execution context" do
    post = create_event_post

    expect(post.event).to be_present
    expect(post.event.closed?).to eq(false)

    result = execute_event_action(post, "close")

    post.reload
    post.association(:event).reload

    expect(post.raw).to include("closed=true")
    expect(post.event.closed?).to eq(true)

    expect(result["event"]).to include(
      "id" => post.event.id,
      "post_id" => post.id,
      "topic_id" => post.topic_id,
      "closed" => true,
    )
  end

  it "opens an event through the real workflow execution context" do
    post = create_event_post(attributes: ' closed="true"')

    expect(post.event).to be_present
    expect(post.event.closed?).to eq(true)

    result = execute_event_action(post, "open")

    post.reload
    post.association(:event).reload

    expect(post.raw).not_to match(/\sclosed\s*=/i)
    expect(post.event.closed?).to eq(false)

    expect(result["event"]).to include(
      "id" => post.event.id,
      "post_id" => post.id,
      "topic_id" => post.topic_id,
      "closed" => false,
    )
  end

  it "opens an event with a capitalized closed attribute" do
    post = create_event_post(attributes: ' Closed="true"')

    expect(post.event).to be_closed

    event_id = post.event.id
    expected_raw = post.raw.sub(' Closed="true"', "")

    execute_event_action(post, "open")

    post.reload
    post.association(:event).reload

    expect(post.event).to be_present
    expect(post.event.id).to eq(event_id)
    expect(post.event).not_to be_closed
    expect(post.raw).to eq(expected_raw)
  end

  it "preserves an event when closed and start attributes are adjacent" do
    post =
      PostCreator.create!(
        admin,
        title: "Workflow event adjacent attributes",
        raw:
          "[event closed=\"true\"start=\"2030-04-24 14:15\" " \
            "end=\"2030-04-24 15:15\" timezone=\"UTC\" status=\"public\"]\n" \
            "Event description\n" \
            "[/event]",
      )

    post.reload
    post.association(:event).reload

    expect(post.event).to be_closed

    expect(post.event.status).to eq(DiscourseEvents::Events::Event.statuses[:public])

    event_id = post.event.id
    invitee =
      Fabricate(
        :post_event_invitee,
        event: post.event,
        status: DiscourseEvents::Events::Invitee.statuses[:going],
      )
    invitee_status = invitee.status

    execute_event_action(post, "open")

    post.reload
    post.association(:event).reload

    expect(post.event).to be_present
    expect(post.event.id).to eq(event_id)
    expect(post.event).not_to be_closed
    expect(post.raw).to start_with('[event start="2030-04-24 14:15"')
    expect(post.event.status).to eq(DiscourseEvents::Events::Event.statuses[:public])
    expect(invitee.reload.event).to eq(post.event)
    expect(invitee.status).to eq(invitee_status)
  end

  it "closes an event when its post contains a hashtag" do
    post = create_event_post(description: "Discuss in #general")

    expect(post.event).not_to be_closed

    execute_event_action(post, "close")

    post.reload
    post.association(:event).reload

    expect(post.event).to be_closed
    expect(post.raw).to include("Discuss in #general")
    expect(post.raw).to include("closed=true")
  end

  it "opens an event when its post contains a hashtag" do
    post = create_event_post(attributes: ' closed="true"', description: "Discuss in #general")

    expect(post.event).to be_closed

    execute_event_action(post, "open")

    post.reload
    post.association(:event).reload

    expect(post.event).not_to be_closed
    expect(post.raw).to include("Discuss in #general")
    expect(post.raw).not_to match(/\sclosed\s*=/i)
  end

  it "preserves quoted attributes when closing an event" do
    attributes = ' location="Room ] closed=true"'
    post = create_event_post(attributes:)

    execute_event_action(post, "close")

    expect(post.reload.raw).to include(attributes, " closed=true]")
    expect(post.event).to be_closed
  end

  it "preserves quoted attributes when opening an event" do
    attributes = ' location="Room ] closed=true"'
    post = create_event_post(attributes: attributes + ' closed="true"')
    expected_raw = post.raw.sub(' closed="true"', "")

    execute_event_action(post, "open")

    expect(post.reload.raw).to eq(expected_raw)
    expect(post.event).not_to be_closed
  end

  it "preserves Unicode-quoted attributes when closing an event" do
    attributes = " location=«Room ] closed=true»"
    post = create_event_post(attributes:)

    execute_event_action(post, "close")

    expect(post.reload.event).to be_closed
    expect(post.event.location).to eq("Room ] closed=true")
  end

  it "edits the event after a fenced BBCode example" do
    example = "```\n[event start=\"2030-04-24 14:15\"]\nExample\n[/event]\n```\n\n"
    post = create_event_post
    PostRevisor.new(post).revise!(admin, { raw: example + post.raw })

    execute_event_action(post, "close")

    expect(post.reload.raw).to start_with(example)
    expect(post.event).to be_closed
  end

  it "preserves a concurrent organizer edit" do
    post = create_event_post

    updated_raw = post.raw.sub("Event description", "Updated event description")

    allow(PrettyText).to receive(
      :update_bbcode_attributes,
    ).and_wrap_original do |original, *args, **kwargs|
      new_raw = original.call(*args, **kwargs)

      concurrent_post = Post.find(post.id)
      expect(PostRevisor.new(concurrent_post).revise!(admin, { raw: updated_raw })).to eq(true)

      new_raw
    end

    aggregate_failures do
      expect { execute_event_action(post, "close") }.to raise_error(
        DiscourseWorkflows::NodeError,
        I18n.t("edit_conflict"),
      )

      expect(post.reload.raw).to eq(updated_raw)

      post.association(:event).reload
      expect(post.event).not_to be_closed
    end

    expect(PrettyText).to have_received(:update_bbcode_attributes).once
  end

  it "leaves an already closed event unchanged" do
    post = create_event_post(attributes: ' closed="true"')

    expect { execute_event_action(post, "close") }.not_to change {
      post.reload.attributes.slice("raw", "version")
    }
    expect(post.event).to be_closed
  end

  it "does not recursively trigger post edited workflows" do
    post = create_event_post
    publish_post_edited_workflow

    before_count = post_edited_workflow_job_count

    execute_event_action(post, "close")

    expect(post_edited_workflow_job_count).to eq(before_count)
    expect(post.reload.event.closed?).to eq(true)
  end
end
