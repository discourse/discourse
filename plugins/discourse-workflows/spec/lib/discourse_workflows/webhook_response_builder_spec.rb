# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::WebhookResponseBuilder do
  describe ".last_node" do
    fab!(:execution) { Fabricate(:discourse_workflows_execution, status: :success) }

    let(:shown_item) { { "json" => { "public" => "shown" } } }
    let(:private_item) { { "json" => { "private" => "hidden" } } }

    def record_steps(outputs:, status: "success", metadata: {})
      steps = {
        "Earlier" => {
          "status" => "success",
          "output" => [private_item],
        },
        "Last" => {
          "status" => status,
          "output" => outputs.flatten,
          "metadata" => metadata,
        },
      }
      Fabricate(
        :discourse_workflows_execution_data,
        execution:,
        data: {
          "entries" =>
            steps.each_with_index.to_h do |(name, step), position|
              [name, [step.merge("node_name" => name, "position" => position)]]
            end,
          "run_data" => {
            "Last" => [{ "outputs" => outputs.map { |items| { "items" => items } } }],
          },
        },
      )
    end

    def last_node_response
      described_class.last_node(execution.reload, { "response_data" => "all_entries" })
    end

    it "returns a generic error when the execution failed" do
      record_steps(status: "error", outputs: [])
      execution.update!(status: :error)

      expect(last_node_response).to have_attributes(
        status_code: 422,
        body: {
          "error" => I18n.t("discourse_workflows.errors.workflow_failed"),
        },
      )
    end

    it "returns no items when the last step was filtered" do
      record_steps(status: "filtered", outputs: [[], [private_item]])

      expect(last_node_response.body).to eq([])
    end

    it "returns no items when the last step continued past an error" do
      record_steps(outputs: [[private_item]], metadata: { "handled_error" => {} })

      expect(last_node_response.body).to eq([])
    end

    it "returns only the primary output items the last step processed" do
      failed_item = private_item.merge("error" => {})
      record_steps(
        outputs: [[failed_item, shown_item], [private_item]],
        metadata: {
          "item_errors" => [{ "items" => [0] }],
        },
      )

      expect(last_node_response.body).to eq([shown_item["json"]])
    end
  end
end
