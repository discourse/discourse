# frozen_string_literal: true

RSpec.describe Jobs::DiscourseWorkflows::ResumeWaitingExecution do
  subject(:execute_job) do
    described_class.new.execute(execution_id: execution.id, resume_token: execution.resume_token)
  end

  fab!(:workflow) { Fabricate(:discourse_workflows_workflow, published: true) }
  fab!(:execution) do
    Fabricate(
      :discourse_workflows_execution,
      workflow:,
      status: :waiting,
      waiting_until: 1.minute.ago,
      resume_token: "wait-token",
    )
  end

  it "leaves the execution waiting when the plugin is disabled" do
    SiteSetting.enable_discourse_workflows = false

    expect { execute_job }.not_to change { execution.reload.attributes }
  end

  it "leaves the execution untouched when another worker already claimed it" do
    allow(::DiscourseWorkflows::Execution).to receive(:claim_for_resume).and_return(nil)

    expect { execute_job }.not_to change { execution.reload.attributes }
  end

  it "no-ops when the execution is no longer waiting" do
    execution.update!(status: :running)

    expect { execute_job }.not_to change { execution.reload.attributes }
  end

  context "when the timeout action is fail" do
    before { execution.update!(timeout_action: "fail") }

    it "fails the execution with the existing timeout error and clears its wait state" do
      execute_job

      expect(execution.reload).to have_attributes(
        status: "error",
        error: I18n.t("discourse_workflows.errors.approval_timed_out"),
        waiting_node_id: nil,
        waiting_until: nil,
        resume_token: nil,
        timeout_action: nil,
      )
    end
  end

  context "when nobody clicks a modal button" do
    let(:execution) do
      graph =
        build_workflow_graph do |builder|
          builder.node "start", "trigger:manual"
          builder.node "prompt",
                       "action:modal",
                       configuration: {
                         "target_user" => workflow.created_by.username,
                         "title" => "Approve?",
                         "buttons" => {
                           "values" => [{ "label" => "Approve", "value" => "approve" }],
                         },
                       }
          builder.node "after", "action:log"
          builder.chain "start", "prompt", "after"
        end
      modal_workflow = Fabricate(:discourse_workflows_workflow, published: true, **graph)
      DiscourseWorkflows::Executor.new(modal_workflow, "start", {}).run
    end

    it "ends at the wait ceiling without an error and without running the next step" do
      freeze_time
      expect(execution).to be_waiting
      freeze_time(execution.waiting_until + 1.second)

      execute_job

      expect(execution.reload).to have_attributes(status: "success", error: nil)
      data = execution.execution_data
      expect(data.find_step(node_id: "prompt")).to include(
        "status" => "skipped",
        "error" => I18n.t("discourse_workflows.errors.prompt_unanswered"),
        "output" => [],
      )
      expect(data.find_step(node_id: "after")).to be_nil
    end
  end
end
