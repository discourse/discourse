# frozen_string_literal: true

# name: discourse-workflows
# about: Workflow automation system for Discourse
# meta_topic_id: 407100
# version: 0.1
# authors: Discourse
# url: https://github.com/discourse/discourse-workflows

enabled_site_setting :enable_discourse_workflows

module ::DiscourseWorkflows
  PLUGIN_NAME = "discourse-workflows"
  TEMPLATES_PATH = File.expand_path("config/templates", __dir__)
  REVIEWABLE_SCORE_CONTEXT_PREFIX = "discourse_workflows:workflow:"

  def self.reviewable_score_context(workflow_id)
    "#{REVIEWABLE_SCORE_CONTEXT_PREFIX}#{workflow_id}" if workflow_id.present?
  end

  def self.review_agent(exec_ctx, item_index:)
    agents = exec_ctx.nearest_upstream_metadata("review_agent", item_index:)
    agents.first if agents&.one?
  end

  def self.record_review_agent(reviewable, exec_ctx, item_index:)
    agent = review_agent(exec_ctx, item_index:)
    return if !agent

    agent_id = agent.fetch("id").to_s

    reviewable.with_lock do
      DiscourseWorkflows::ReviewableAgent.insert_all(
        [{ reviewable_id: reviewable.id, ai_agent_id: agent_id, created_at: Time.current }],
        unique_by: %i[reviewable_id ai_agent_id],
      )

      # Keep legacy readers working during the rollback window.
      payload = reviewable.payload || {}
      agent_ids = Array(payload["workflow_review_agent_ids"])
      next if agent_ids.include?(agent_id)

      reviewable.update!(
        payload: payload.merge("workflow_review_agent_ids" => agent_ids + [agent_id]),
      )
    end
  end

  def self.review_attribution(exec_ctx, item_index:, flag_type:, escape: false)
    agent = review_agent(exec_ctx, item_index:)
    values = { workflow_name: exec_ctx.get_workflow.name }
    key = "discourse_workflows.#{flag_type}.flagged_by_workflow"
    if agent
      key = "discourse_workflows.#{flag_type}.flagged_by_agent"
      values[:agent_name] = agent.fetch("name")
    end
    values.transform_values! { |value| ERB::Util.html_escape(value) } if escape
    I18n.t(key, **values)
  end
end

require_relative "lib/discourse_workflows/engine"
require_relative "lib/discourse_workflows/plugin_node_registration"

register_asset "stylesheets/common/index.scss"
register_svg_icon "bolt"
register_svg_icon "code-branch"
register_svg_icon "gear"
register_svg_icon "arrows-split-up-and-left"
register_svg_icon "list"
register_svg_icon "arrow-rotate-right"
register_svg_icon "arrows-turn-to-dots"
register_svg_icon "globe"
register_svg_icon "table"
register_svg_icon "table-cells"
register_svg_icon "expand"
register_svg_icon "magnifying-glass-minus"
register_svg_icon "magnifying-glass-plus"
register_svg_icon "user-check"
register_svg_icon "calendar-days"
register_svg_icon "rectangle-list"
register_svg_icon "trash-can"
register_svg_icon "broom"
register_svg_icon "arrow-pointer"
register_svg_icon "note-sticky"
register_svg_icon "palette"
register_svg_icon "reply"
register_svg_icon "triangle-exclamation"
register_svg_icon "flag"
register_svg_icon "clock"
register_svg_icon "business-time"
register_svg_icon "dollar-sign"
register_svg_icon "comments"
register_svg_icon "pause"
register_svg_icon "window-maximize"
register_svg_icon "user-plus"
register_svg_icon "user-minus"
register_svg_icon "user-xmark"
register_svg_icon "grip-vertical"
register_svg_icon "paragraph"
register_svg_icon "arrow-down-a-z"
register_svg_icon "layer-group"
register_svg_icon "copy"
register_svg_icon "paste"
register_svg_icon "scissors"
register_svg_icon "sliders"

add_admin_route "discourse_workflows.admin.title", "discourse-workflows", use_new_show_route: true

DiscoursePluginRegistry.define_filtered_register(:discourse_workflows_nodes)
DiscoursePluginRegistry.define_filtered_register(:discourse_workflows_credential_types)

after_initialize do
  register_admin_feature_summary("workflow-list", "DiscourseWorkflows::AdminSummary")

  Rails.application.config.filter_parameters += %i[signature]

  add_custom_reviewable_filter(
    [
      :workflow_id,
      proc do |results, value|
        context = DiscourseWorkflows.reviewable_score_context("%")
        if value != :all
          workflow_id = value.to_s[/\A[1-9]\d*\z/]
          next results if !workflow_id

          context = DiscourseWorkflows.reviewable_score_context(workflow_id)
        end

        results.where(<<~SQL, context:)
          EXISTS (
            SELECT 1
            FROM reviewable_scores
            WHERE reviewable_scores.reviewable_id = reviewables.id
            AND reviewable_scores.context LIKE :context
          )
        SQL
      end,
    ],
    type_filter: {
      id: "discourse_workflows:workflow",
      value: :all,
    },
    reason_filters: -> do
      # The explicit prefix check lets PostgreSQL use the partial index on workflow scores.
      DiscourseWorkflows::Workflow
        .where(<<~SQL, prefix: DiscourseWorkflows::REVIEWABLE_SCORE_CONTEXT_PREFIX)
          EXISTS (
            SELECT 1
            FROM reviewable_scores
            JOIN reviewables ON reviewables.id = reviewable_scores.reviewable_id
            WHERE starts_with(reviewable_scores.context, :prefix)
              AND reviewable_scores.context = :prefix || discourse_workflows_workflows.id
          )
        SQL
        .order(:name)
        .pluck(:id, :name)
        .map do |id, name|
          { id: DiscourseWorkflows.reviewable_score_context(id), name:, value: id }
        end
    end,
  )

  add_custom_reviewable_filter(
    [
      :workflow_review_agent_id,
      proc do |results, value|
        agent_id = value.to_s
        next results if !agent_id.match?(/\A-?[1-9][0-9]*\z/)

        results.where(
          id:
            DiscourseWorkflows::ReviewableAgent.where(ai_agent_id: agent_id.to_i).select(
              :reviewable_id,
            ),
        )
      end,
    ],
    reason_filters: -> do
      next [] if !defined?(AiAgent)

      AiAgent
        .where(<<~SQL)
          EXISTS (
            SELECT 1 FROM discourse_workflows_reviewable_agents
            WHERE discourse_workflows_reviewable_agents.ai_agent_id = ai_agents.id
          )
        SQL
        .order(:name)
        .pluck(:id, :name)
        .map { |id, name| { id: "discourse_workflows:agent:#{id}", name:, value: id } }
    end,
  )

  add_to_class(:guardian, :can_manage_workflows?) { is_admin? }

  nodes_dir = File.join(File.dirname(__FILE__), "lib/discourse_workflows/nodes")
  Dir.glob(File.join(nodes_dir, "**/*.rb")).each { |f| Rails.autoloaders.main.load_file(f) }

  # Contributing plugins claim their nodes first so that ownership — and the
  # enabled check that rides on it — lands on them rather than on this plugin.
  DiscourseWorkflows.node_registration_ready = true
  DiscourseWorkflows.flush_plugin_node_registrations!

  DiscourseWorkflows::NodeType.registered_nodes.each do |node_class|
    DiscourseWorkflows.register_node(node_class, self)
  end
  DiscourseWorkflows::Registry.reset_indexes!

  DiscoursePluginRegistry.register_discourse_workflows_credential_type(
    "DiscourseWorkflows::CredentialTypes::BasicAuth",
    self,
  )
  DiscoursePluginRegistry.register_discourse_workflows_credential_type(
    "DiscourseWorkflows::CredentialTypes::BearerToken",
    self,
  )
  DiscoursePluginRegistry.register_discourse_workflows_credential_type(
    "DiscourseWorkflows::CredentialTypes::HeaderAuth",
    self,
  )

  if defined?(DiscourseAi)
    require_relative "lib/discourse_workflows/ai/tools/base"
    require_relative "lib/discourse_workflows/ai/graph_digest"
    require_relative "lib/discourse_workflows/ai/progress_publisher"
    require_relative "lib/discourse_workflows/ai/truncation"
    require_relative "lib/discourse_workflows/ai/sample"
    require_relative "lib/discourse_workflows/ai/node_menu"
    require_relative "lib/discourse_workflows/ai/workflow_outline"
    require_relative "lib/discourse_workflows/ai/tools/workflow_node_catalog"
    require_relative "lib/discourse_workflows/ai/tools/workflow_ai_agent_catalog"
    require_relative "lib/discourse_workflows/ai/tools/workflow_node_details"
    require_relative "lib/discourse_workflows/ai/tools/workflow_validate_patch"
    require_relative "lib/discourse_workflows/ai/tools/workflow_ask_questions"
    require_relative "lib/discourse_workflows/ai/tools/workflow_resolve_entity"
    require_relative "lib/discourse_workflows/ai/tools/search_chat_channels"
    require_relative "lib/discourse_workflows/ai/tools/search_chat_integration_channels"
    require_relative "lib/discourse_workflows/ai/tools/workflow_validate_script"
    require_relative "lib/discourse_workflows/ai/tools/data_table_base"
    require_relative "lib/discourse_workflows/ai/tools/data_table_schema"
    require_relative "lib/discourse_workflows/ai/tools/data_table_query"
    require_relative "lib/discourse_workflows/ai/tools/data_table_write"
    require_relative "lib/discourse_workflows/ai_workflow_author"
    require_relative "lib/discourse_workflows/admin_assistant/capability"
    require_relative "lib/discourse_workflows/admin_assistant/workflow_draft"
    require_relative "lib/discourse_workflows/admin_assistant/generate_workflow"
    require_relative "lib/discourse_workflows/admin_assistant/create_workflow"

    admin_assistant_tools = [
      DiscourseWorkflows::AdminAssistant::GenerateWorkflow,
      DiscourseWorkflows::AdminAssistant::CreateWorkflow,
    ]

    register_modifier(:admin_assistant_tools) { |tools, _agent| tools + admin_assistant_tools }
    DiscourseAi.register_admin_assistant_unavailable_explanation do |context|
      DiscourseWorkflows::AdminAssistant::Capability.unavailable_explanation(context&.user)
    end

    DiscourseAi.register_feature(
      module_name: :discourse_workflows,
      feature: :workflow_authoring,
      agent_klass: DiscourseWorkflows::AiWorkflowAuthor,
      enabled_by_setting: "discourse_workflows_ai_authoring_enabled",
      plugin: self,
      entry_point: {
        path: "/admin/plugins/discourse-workflows/workflows/new",
        label: "discourse_workflows.new_workflow",
      },
    )

    DiscourseAi.register_tools(
      admin_assistant_tools +
        [
          DiscourseWorkflows::Ai::Tools::SearchChatChannels,
          DiscourseWorkflows::Ai::Tools::SearchChatIntegrationChannels,
          DiscourseWorkflows::Ai::Tools::DataTableSchema,
          DiscourseWorkflows::Ai::Tools::DataTableQuery,
          DiscourseWorkflows::Ai::Tools::DataTableWrite,
        ],
      plugin: self,
    )
  end

  add_to_serializer :site,
                    :topic_admin_button_workflows,
                    include_condition: -> { scope.is_admin? } do
    DiscourseWorkflows::WorkflowDependency.cached_topic_admin_buttons
  end

  add_to_serializer :site,
                    :post_button_workflows,
                    include_condition: -> do
                      scope.user.present? &&
                        DiscourseWorkflows::WorkflowDependency.cached_post_buttons.present?
                    end do
    DiscourseWorkflows::WorkflowDependency.post_buttons_for(scope.user)
  end

  add_to_serializer :site,
                    :composer_paused_workflows,
                    include_condition: -> do
                      scope.user.present? &&
                        DiscourseWorkflows::WorkflowDependency.cached_composer_paused_triggers.present?
                    end do
    DiscourseWorkflows::WorkflowDependency.composer_paused_triggers_for(scope.user)
  end

  add_to_serializer :current_user,
                    :discourse_workflows_composer_message_last_id,
                    include_condition: -> do
                      DiscourseWorkflows::WorkflowDependency.references_node_type?(
                        DiscourseWorkflows::Nodes::ComposerMessage::V1.identifier,
                      )
                    end do
    MessageBus.last_id(DiscourseWorkflows::Nodes::ComposerMessage::V1.user_channel(object.id))
  end

  on(:draft_saved) do |user, draft_key, data|
    DiscourseWorkflows::ComposerPausedDraftListener.handle(user, draft_key, data)
  end

  add_to_serializer :current_user,
                    :discourse_workflows_user_modal_last_id,
                    include_condition: -> do
                      DiscourseWorkflows::WorkflowDependency.cached_user_modals?
                    end do
    MessageBus.last_id(DiscourseWorkflows::Nodes::Modal::V1.user_channel(object.id))
  end

  on(:site_setting_changed) do |name, old_value, new_value|
    next if name != :enable_discourse_workflows
    next unless new_value && !old_value

    DiscourseWorkflows::PluginEnableHandler.handle!
  end

  # Automatic promotion of an upcoming change does not write the site setting,
  # so :site_setting_changed never fires for it. See UpcomingChanges::NotifyPromotion.
  on(:upcoming_change_enabled) do |name|
    next if name != :enable_discourse_workflows

    # A manual opt-in writes the setting before this event fires, so the
    # :site_setting_changed hook above has already run.
    next if SiteSetting.setting_modified_from_default?(:enable_discourse_workflows)

    DiscourseWorkflows::PluginEnableHandler.handle!
  end

  register_stat("total", stat_type: :workflows) { DiscourseWorkflows::Statistics.total }
  register_stat("created", stat_type: :workflows) { DiscourseWorkflows::Statistics.created }
  register_stat("edited", stat_type: :workflows) { DiscourseWorkflows::Statistics.edited }
  register_stat("executed", stat_type: :workflows) { DiscourseWorkflows::Statistics.executed }
  register_stat("executions", stat_type: :workflows) { DiscourseWorkflows::Statistics.executions }
end
