# frozen_string_literal: true

module DiscourseWorkflowsSpecHelper
  extend ActiveSupport::Concern

  included do
    before do
      SiteSetting.enable_discourse_workflows = true
      SiteSetting.external_system_avatars_url = "https://example.com/avatar/{username}.png"
      DiscourseWorkflows::Registry.reset_indexes!
      Jobs::DiscourseWorkflows::ExecuteWorkflow.jobs.clear
      Jobs::DiscourseWorkflows::ExecuteManualWorkflow.jobs.clear
      Jobs::DiscourseWorkflows::ResumeWebhookWaiting.jobs.clear
      Jobs::DiscourseWorkflows::ResumeWaitingExecution.jobs.clear
      Jobs::DiscourseWorkflows::RunWorkflowCall.jobs.clear
    end
  end
end

RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/plugins/discourse-workflows/spec/}) do |metadata|
    metadata[:discourse_workflows] = true
  end

  config.include DiscourseWorkflowsSpecHelper, discourse_workflows: true
end

if defined?(FastFabricator)
  FastFabricator.allow_plugin("discourse-workflows", kinds: %i[user])
  FastFabricator.register_dirty_model(DiscourseWorkflows::Workflow, kinds: %i[user])
end
