# frozen_string_literal: true

RSpec.describe "Waiting form pages" do
  fab!(:workflow) do
    graph =
      build_workflow_graph do |g|
        g.node "trigger-1",
               "trigger:form",
               name: "Form Trigger",
               configuration: {
                 "uuid" => "a1b2c3d4-e5f6-7890-abcd-ef0123456789",
                 "form_title" => "Test Form",
                 "form_fields" => [
                   { "field_label" => "Name", "field_type" => "text", "required" => true },
                 ],
                 "response_mode" => "on_received",
               }
      end
    Fabricate(:discourse_workflows_workflow, published: true, **graph)
  end

  let(:form_uuid) { workflow.nodes.find { |n| n["type"] == "trigger:form" }["webhookId"] }
  let(:form_path) { "/workflows/form/#{form_uuid}.json" }

  let(:origin_headers) { { "Origin" => "http://#{Discourse.current_hostname}" } }
  let(:initial_resume_token) do
    get form_path
    expect(response).to have_http_status(:ok)
    response.parsed_body["resume_token"]
  end

  before do
    extra =
      build_workflow_graph do |g|
        g.node "form-action-1",
               "action:form",
               name: "Second Page",
               configuration: {
                 "page_type" => "page",
                 "form_fields" => [
                   { "field_label" => "Email", "field_type" => "text", "required" => false },
                   {
                     "field_label" => "Tracking ID",
                     "field_name" => "tracking_id",
                     "field_type" => "hiddenField",
                   },
                 ],
               }
        g.node "form-completion-1",
               "action:form",
               name: "Completion",
               configuration: {
                 "page_type" => "completion",
                 "on_submission" => "completion_screen",
                 "completion_title" => "={{ $json.email }}",
                 "completion_message" => "={{ $trigger.name }}",
               }
      end
    workflow.update!(
      nodes: workflow.nodes + extra[:nodes],
      connections:
        workflow_connections_for(
          workflow.nodes + extra[:nodes],
          %w[trigger-1 form-action-1],
          %w[form-action-1 form-completion-1],
        ),
    )
    publish_workflow!(workflow)
  end

  it "returns signed waiting URLs without exposing the raw waiting token" do
    post form_path,
         params: {
           resume_token: initial_resume_token,
           form_data: {
             name: "Test User",
           },
         },
         headers: origin_headers
    expect(response).to have_http_status(:ok)

    expect(response.parsed_body).not_to have_key("resume_token")
    expect(response.parsed_body["form_waiting_url"]).to be_present
    expect(response.parsed_body["form_submit_url"]).to be_present
    expect(response.parsed_body["form_status_url"]).to be_present

    execution = DiscourseWorkflows::Execution.last
    expect(execution.status).to eq("waiting")
    expect(execution.waiting_node_id).to eq("form-action-1")
    expect(
      response.parsed_body.values_at("form_waiting_url", "form_submit_url", "form_status_url").join,
    ).not_to include(execution.resume_token)

    post response.parsed_body["form_submit_url"],
         params: {
           form_data: {
             email: "test@example.com",
           },
         },
         headers: origin_headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).not_to have_key("resume_token")

    execution.reload
    expect(execution.status).to eq("success")
  end

  it "serves and resumes a waiting form through waiting execution endpoints" do
    post form_path,
         params: {
           resume_token: initial_resume_token,
           form_data: {
             name: "Test User",
           },
         },
         headers: origin_headers
    expect(response).to have_http_status(:ok)

    waiting_url = response.parsed_body["form_waiting_url"]
    submit_url = response.parsed_body["form_submit_url"]
    status_url = response.parsed_body["form_status_url"]

    get status_url
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["status"]).to eq("form_waiting")

    get waiting_url
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).not_to have_key("resume_token")
    expect(response.parsed_body["fields"].first["name"]).to eq("email")

    post submit_url, params: { form_data: { email: "test@example.com" } }, headers: origin_headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body["status"]).to eq("success")
    expect(response.parsed_body["form_completion"]).to include(
      "completion_title" => "test@example.com",
      "completion_message" => "Test User",
    )
    expect(DiscourseWorkflows::Execution.last.execution_data.context_data).not_to have_key(
      "__form_completion",
    )
    completion_step =
      DiscourseWorkflows::Execution.last.execution_data.steps_array.find do |step|
        step["node_id"] == "form-completion-1"
      end
    expect(completion_step.dig("metadata", "form_completion")).to include(
      "completion_title" => "test@example.com",
      "completion_message" => "Test User",
    )
  end

  it "carries query-backed hidden values through downstream form pages" do
    get form_path, params: { tracking_id: "campaign-42" }
    expect(response).to have_http_status(:ok)

    post form_path,
         params: {
           resume_token: response.parsed_body["resume_token"],
           form_data: {
             name: "Test User",
           },
         },
         headers: origin_headers
    expect(response).to have_http_status(:ok)

    get response.parsed_body["form_waiting_url"]
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).not_to have_key("form_fields")
    expect(response.parsed_body["fields"].pluck("name")).not_to include("tracking_id")

    post response.parsed_body["form_submit_url"],
         params: {
           form_data: {
             email: "test@example.com",
             tracking_id: "client-tamper",
           },
         },
         headers: origin_headers
    expect(response).to have_http_status(:ok)

    form_step =
      DiscourseWorkflows::Execution.last.execution_data.steps_array.find do |step|
        step["node_id"] == "form-action-1" &&
          step["status"] == DiscourseWorkflows::Executor::Step::SUCCESS
      end
    expect(form_step.dig("output", 0, "json")).to include(
      "email" => "test@example.com",
      "tracking_id" => "campaign-42",
      "form_query_parameters" => {
        "tracking_id" => "campaign-42",
      },
    )
  end
end
