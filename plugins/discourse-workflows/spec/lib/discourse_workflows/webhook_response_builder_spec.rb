# frozen_string_literal: true

RSpec.describe DiscourseWorkflows::WebhookResponseBuilder do
  describe ".last_node" do
    fab!(:execution) { Fabricate(:discourse_workflows_execution, status: :success) }

    let(:parameters) do
      {
        "response_code" => "201",
        "response_data" => "all_entries",
        "response_headers" => {
          "values" => [{ "key" => "X-Workflow", "value" => "1" }],
        },
      }
    end
    let(:shown_item) { { "json" => { "public" => "shown" } } }
    let(:private_item) { { "json" => { "private" => "hidden" } } }
    let(:failed_item) { private_item.merge("error" => { "message" => "Boom" }) }

    def step(name, position:, outputs:, status: "success", metadata: {})
      {
        "node_name" => name,
        "position" => position,
        "status" => status,
        "metadata" => metadata,
      }.merge("output" => outputs.flatten)
    end

    def run(outputs)
      { "outputs" => outputs.map { |items| { "items" => items } } }
    end

    def record_last_step(outputs:, **attributes)
      earlier_outputs = [[private_item]]
      Fabricate(
        :discourse_workflows_execution_data,
        execution:,
        data: {
          "entries" => {
            "earlier" => [step("Earlier", position: 0, outputs: earlier_outputs)],
            "last" => [step("Last", position: 1, outputs:, **attributes)],
          },
          "run_data" => {
            "Earlier" => [run(earlier_outputs)],
            "Last" => [run(outputs)],
          },
        },
      )
      execution.reload
    end

    it "returns the output of the last executed step with the configured response" do
      record_last_step(outputs: [[shown_item]])

      expect(described_class.last_node(execution, parameters)).to have_attributes(
        status_code: 201,
        headers: {
          "X-Workflow" => "1",
        },
        body: [shown_item["json"]],
      )
    end

    it "returns a generic error when the execution failed after a successful step" do
      record_last_step(outputs: [[private_item]])
      execution.update!(status: :error)

      expect(described_class.last_node(execution, parameters)).to have_attributes(
        status_code: 422,
        headers: {
        },
        body: {
          "error" => I18n.t("discourse_workflows.errors.workflow_failed"),
        },
      )
    end

    it "returns no items when the last step was filtered" do
      record_last_step(status: "filtered", outputs: [[], [private_item]])

      expect(described_class.last_node(execution, parameters).body).to eq([])
    end

    it "returns no items when the last step continued past an error" do
      record_last_step(
        outputs: [[private_item]],
        metadata: {
          "handled_error" => {
            "message" => "Boom",
          },
        },
      )

      expect(described_class.last_node(execution, parameters).body).to eq([])
    end

    it "omits items from the secondary outputs of the last step" do
      record_last_step(outputs: [[shown_item], [private_item]])

      expect(described_class.last_node(execution, parameters).body).to eq([shown_item["json"]])
    end

    it "omits the items the last step failed to process" do
      record_last_step(
        outputs: [[failed_item, shown_item]],
        metadata: {
          "item_errors" => [{ "message" => "Boom", "items" => [0] }],
        },
      )

      expect(described_class.last_node(execution, parameters).body).to eq([shown_item["json"]])
    end

    it "returns items the last step produced from an earlier step's error" do
      record_last_step(outputs: [[shown_item.merge("error" => { "message" => "Boom" })]])

      expect(described_class.last_node(execution, parameters).body).to eq([shown_item["json"]])
    end
  end
end
