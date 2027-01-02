# frozen_string_literal: true

# name: discourse-ai
# about: Enables integration between AI modules and features in Discourse
# meta_topic_id: 259214
# version: 0.0.1
# authors: Discourse
# url: https://github.com/discourse/discourse/tree/main/plugins/discourse-ai

require "tokenizers"
require "tiktoken_ruby"
require "discourse_ai/tokenizers"
require "ed25519"
require "smarter_json"
require "json_completer"

enabled_site_setting :discourse_ai_enabled

register_asset "stylesheets/common/streaming.scss"
register_asset "stylesheets/common/ai-blinking-animation.scss"
register_asset "stylesheets/common/ai-user-settings.scss"
register_asset "stylesheets/common/ai-features.scss"
register_asset "stylesheets/common/ai-review-bulk.scss"
register_asset "stylesheets/common/ai-review-scan.scss"
register_asset "stylesheets/common/ai-payload-viewer.scss"
register_asset "stylesheets/common/ai-decoded-transcript.scss"

register_asset "stylesheets/admin/ai-features-editor.scss", :admin
register_asset "stylesheets/admin/ai-external-agents.scss", :admin
register_asset "stylesheets/admin/ai-logs.scss", :admin
register_asset "stylesheets/admin/ai-tool-arguments.scss", :admin
register_asset "stylesheets/admin/ai-concepts.scss", :admin

register_asset "stylesheets/modules/translation/admin/translations.scss", :admin

register_asset "stylesheets/modules/ai-helper/common/ai-helper.scss"
register_asset "stylesheets/modules/ai-helper/desktop/ai-helper-fk-modals.scss", :desktop
register_asset "stylesheets/modules/ai-helper/mobile/ai-helper.scss", :mobile

register_asset "stylesheets/modules/summarization/common/ai-summary.scss"
register_asset "stylesheets/modules/summarization/desktop/ai-summary.scss", :desktop

register_asset "stylesheets/modules/summarization/common/ai-gists.scss"

register_asset "stylesheets/modules/admin-dashboard/common/admin-dashboard-highlight.scss"
register_asset "stylesheets/modules/ai-bot/common/bot-replies.scss"
register_asset "stylesheets/modules/ai-bot/common/ai-agent.scss"
register_asset "stylesheets/modules/ai-bot/common/ai-discobot-discoveries.scss"
register_asset "stylesheets/modules/ai-bot/common/ai-search.scss"
register_asset "stylesheets/modules/ai-bot/mobile/ai-agent.scss", :mobile

register_asset "stylesheets/modules/ai-bot-conversations/common.scss"
register_asset "stylesheets/modules/ai-bot-conversations/docked-composer.scss"

register_asset "stylesheets/modules/embeddings/common/semantic-related-topics.scss"
register_asset "stylesheets/modules/embeddings/common/semantic-search.scss"

register_asset "stylesheets/modules/sentiment/common/dashboard.scss"

register_asset "stylesheets/modules/llms/common/ai-llms-editor.scss"
register_asset "stylesheets/modules/llms/common/ai-secret-selector.scss"
register_asset "stylesheets/modules/embeddings/common/ai-embedding-editor.scss"

register_asset "stylesheets/modules/llms/common/usage.scss"
register_asset "stylesheets/modules/llms/common/spam.scss"
register_asset "stylesheets/modules/llms/common/ai-llm-quotas.scss"
register_asset "stylesheets/modules/llms/common/ai-credit-bar.scss"

register_asset "stylesheets/modules/ai-bot/common/ai-tools.scss"

register_asset "stylesheets/modules/ai-bot/common/ai-artifact.scss"
register_asset "stylesheets/modules/ai-bot/common/ai-tool-approval.scss"

module ::DiscourseAi
  PLUGIN_NAME = "discourse-ai"

  def self.public_asset_path(name)
    File.expand_path(File.join(__dir__, "public", name))
  end
end

Rails.autoloaders.main.push_dir(File.join(__dir__, "lib"), namespace: DiscourseAi)

require_relative "lib/engine"
require_relative "lib/configuration/module"
require_relative "lib/mcp/oauth_token_store"
require_relative "lib/mcp/oauth_discovery"
require_relative "lib/mcp/oauth_client_registration"
require_relative "lib/mcp/oauth_flow"

# Other plugins can register features through this register.
DiscoursePluginRegistry.define_filtered_register(:external_ai_features)
DiscoursePluginRegistry.define_filtered_register(:external_ai_tools)
# Not filtered: these explain why a feature is unavailable, including when the
# plugin that provides it is disabled.
DiscoursePluginRegistry.define_register(:admin_assistant_unavailable_explanations, Array)

DiscourseAi::Configuration::Module::NAMES.each do |module_name|
  register_site_setting_area("ai-features/#{module_name}")
end

register_bot_role_return_destination(:ai_external_agent) do |guardian, bot, agent_id|
  if guardian.can_view_bot_roles?(bot) &&
       AiAgent.exists?(id: agent_id, external_bot: true, user_id: bot.id)
    Rails.application.routes.url_helpers.external_ai_agent_path(
      id: agent_id,
      script_name: Discourse.base_path,
    )
  end
end

after_initialize do
  reloadable_patch { ::BotUser.prepend DiscourseAi::BotUserExtensions }

  add_to_serializer(
    :admin_user_list,
    :sources,
    respect_plugin_enabled: false,
    include_condition: -> { scope.is_admin? && object.bot? && @options[:user_ids].present? },
  ) do
    # Collection serializers share options, keeping these lookups bounded to one batch per page.
    sources_by_user_id =
      @options[:discourse_ai_bot_sources] ||= DiscourseAi::AiBot::Sources.for_user_ids(
        @options[:user_ids],
      )
    sources_by_user_id.fetch(object.id, [])
  end

  # Disabling an agent deactivates its bot; a disabled plugin only dims them in the list.
  add_to_serializer(
    :admin_user_list,
    :bot_inactive,
    respect_plugin_enabled: false,
    include_condition: -> do
      !SiteSetting.discourse_ai_enabled && scope.is_admin? && object.bot? &&
        @options[:user_ids].present?
    end,
  ) do
    sources_by_user_id =
      @options[:discourse_ai_bot_sources] ||= DiscourseAi::AiBot::Sources.for_user_ids(
        @options[:user_ids],
      )
    sources_by_user_id.fetch(object.id, []).present?
  end

  add_to_serializer(
    :admin_detailed_user,
    :sources,
    respect_plugin_enabled: false,
    include_condition: -> { scope.is_admin? && object.bot? },
  ) { DiscourseAi::AiBot::Sources.for_user_ids([object.id]).fetch(object.id, []) }

  register_admin_feature_summary("llms-and-usage", "DiscourseAi::AdminSummaries::LlmsAndUsage")
  register_admin_feature_summary("spam", "DiscourseAi::AdminSummaries::Spam")
  register_admin_feature_summary("localization", "DiscourseAi::AdminSummaries::Translations")

  register_admin_dashboard_section(
    id: "ask_ai",
    enabled: -> { SiteSetting.ai_ask_ai_enabled },
  ) do |start_date:, end_date:, current_user:|
    DiscourseAi::AdminDashboard::AskAi.build(start_date:, end_date:, current_user:)
  end

  register_modifier(:discourse_workflows_stats_summary) do |stats, context|
    if SiteSetting.discourse_ai_enabled && context[:workflow_id].present?
      stats.merge(ai_usage: DiscourseAi::WorkflowUsage.for(**context))
    else
      stats
    end
  end

  register_modifier(:site_setting_result) do |setting_result|
    if setting_result[:setting] == :ai_discover_enabled && !SiteSetting.ai_discover_enabled
      setting_result[:disabled] = true
    end
    setting_result
  end

  if defined?(Rack::MiniProfiler)
    Rack::MiniProfiler.config.skip_paths << "/discourse-ai/ai-bot/artifacts"
  end

  # Avoid a mini_sql warning ("no type cast defined") by registering a halfvec text decoder.
  if !GlobalSetting.skip_db?
    if halfvec_oid = DB.query_single("SELECT oid FROM pg_type WHERE typname = 'halfvec'").first
      DB.type_map.add_coder(PG::TextDecoder::String.new(oid: halfvec_oid))
    end
  end

  # do not autoload this cause we may have no namespace
  reloadable_patch do
    Dir["#{__dir__}/discourse_automation/*.rb"].each { |file| load file } # rubocop:disable Discourse/Plugins/UseRequireRelative
  end

  if respond_to?(:register_discourse_workflows_node)
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::AiAgent::V1 }
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::AiTool::V1 }
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::McpTool::V1 }
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::Classify::V1 }
    register_discourse_workflows_node { DiscourseWorkflows::Nodes::PostLocaleDetected::V1 }
  end

  add_admin_route("discourse_ai.title", "discourse-ai", { use_new_show_route: true })

  register_seedfu_fixtures(Rails.root.join("plugins/discourse-ai/db/fixtures/agents"))

  [
    DiscourseAi::Embeddings::EntryPoint.new,
    DiscourseAi::Sentiment::EntryPoint.new,
    DiscourseAi::AiHelper::EntryPoint.new,
    DiscourseAi::Summarization::EntryPoint.new,
    DiscourseAi::AiBot::EntryPoint.new,
    DiscourseAi::AiModeration::EntryPoint.new,
    DiscourseAi::Translation::EntryPoint.new,
    DiscourseAi::Discover::EntryPoint.new,
    DiscourseAi::Discoveries::EntryPoint.new,
  ].each { |a_module| a_module.inject_into(self) }

  DiscourseAi::InferredConcepts::TopicsFilter.register(self)
  DiscourseAi::InferredConcepts::ActivityReport.register!(self)
  register_admin_dashboard_report_source(DiscourseAi::InferredConcepts::ActivityDashboardProvider)

  register_problem_check ProblemCheck::AiLlmStatus
  register_problem_check ProblemCheck::AiSpamScanErrors
  register_problem_check ProblemCheck::AiLlmVisionDelegation
  register_problem_check ProblemCheck::AiImageCaptionAgent
  register_problem_check ProblemCheck::AiAskAiExternalSource

  register_modifier(:reviewable_automated_detection) do |automated, reviewable|
    scores = reviewable.reviewable_scores

    automated ||
      scores
        .merge(DiscourseAi::Automation.triage_scores)
        .or(
          scores.where(
            user_id: SiteSetting.ai_spam_detection_user_id.presence,
            reviewable_score_type: ReviewableScore.types[:spam],
          ),
        )
        .exists?
  end

  register_reviewable_type ReviewableAiChatMessage
  register_reviewable_type ReviewableAiPost
  register_reviewable_type ReviewableAiToolAction
  add_permitted_reviewable_param :reviewable_ai_tool_action, :post_id

  reloadable_patch do
    Reviewable.has_one :ai_reviewable_suggestion
    Reviewable.after_update do
      if !reopened && (saved_change_to_payload? || saved_change_to_category_id?)
        DiscourseAi::AiModeration::ReviewQueue.invalidate(self)
      end
    end
  end

  register_modifier(:reviewable_preload_relation) do |relation, _user|
    if DiscourseAi::AiModeration::ReviewQueue.enabled?
      relation.preload(:ai_reviewable_suggestion)
    else
      relation
    end
  end

  add_custom_reviewable_filter(
    [
      :ai_outcome,
      ->(items, outcome, context) do
        DiscourseAi::AiModeration::ReviewQueue.filter(items, outcome, status: context[:status])
      end,
    ],
  )
  add_custom_reviewable_filter(
    [
      :ai_reason,
      ->(items, reason, context) do
        next items unless DiscourseAi::AiModeration::ReviewQueue.enabled?
        next items if DiscourseAi::AiModeration::ReviewQueue::REASONS.exclude?(reason)
        scores = ReviewableScore.where(reason:)
        scores = scores.pending if context[:status] == :pending
        items.where(id: scores.select(:reviewable_id))
      end,
    ],
    reason_filters: -> { DiscourseAi::AiModeration::ReviewQueue.reason_options },
  )

  add_to_serializer(
    :reviewable,
    :ai_assessment,
    include_condition: -> do
      object.pending? && DiscourseAi::AiModeration::ReviewQueue.enabled_for_item?(scope, object)
    end,
  ) do
    @ai_assessment ||=
      AiReviewableSuggestionSerializer.new(
        object,
        scope:,
        actions: bundled_actions.flat_map(&:actions),
      ).inline_assessment
  end

  add_to_serializer(
    :reviewable,
    :ai_suggested_action_name,
    include_condition: -> { include_ai_assessment? && ai_assessment[:action_name].present? },
  ) { ai_assessment[:action_name] }

  on(:reviewable_created) do |item|
    Jobs::SuggestReviewableAction.enqueue_for(item) if item.latest_score.nil?
  end

  # Old decisions must not resurface after the plugin is re-enabled.
  # rubocop:disable Discourse/Plugins/UsePluginInstanceOn
  DiscourseEvent.on(:reviewable_score_updated) do |item|
    DiscourseAi::AiModeration::ReviewQueue.invalidate(item)
  end

  DiscourseEvent.on(:reviewable_transitioned_to) do |status, item|
    DiscourseAi::AiModeration::ReviewQueue.invalidate(item) if status == :pending
  end

  DiscourseEvent.on(:post_edited) do |post, _, revisor|
    next unless revisor.reviewable_content_changed?
    Reviewable
      .pending
      .where(target: post)
      .each { |item| item.with_lock { DiscourseAi::AiModeration::ReviewQueue.invalidate(item) } }
  end

  DiscourseEvent.on(:before_reviewable_action) do |item, guardian, params|
    bulk = params.key?(:ai_suggestion_id)
    next unless bulk || params.key?(:ai_inline_suggestion_id)

    suggestion_id = bulk ? params[:ai_suggestion_id] : params[:ai_inline_suggestion_id]
    item.lock!
    policy = DiscourseAi::AiModeration::ReviewableSuggestionPolicy.new(item, guardian)
    lifts_silence = params[:ai_lifts_silence].to_s == "true"
    unless policy.can_apply?(suggestion_id, params[:action_id], bulk:, lifts_silence:)
      raise Reviewable::UpdateConflict
    end
  end
  # rubocop:enable Discourse/Plugins/UsePluginInstanceOn

  on(:reviewable_transitioned_to) do |new_status, reviewable|
    ModelAccuracy.adjust_model_accuracy(new_status, reviewable)
    if DiscourseAi::AiModeration::SpamScanner.enabled?
      DiscourseAi::AiModeration::SpamMetric.update(new_status, reviewable)
    end
  end

  on(:user_destroyed) do |user|
    AiArtifactKeyValue.where(user_id: user.id).delete_all
    AiArtifactShareKeyValue.where(
      ai_artifact_share_id: AiArtifactShare.where(user_id: user.id).select(:id),
    ).delete_all
    AiArtifactShareKeyValue.where(user_id: user.id).delete_all
    AiArtifactShare.where(user_id: user.id).delete_all
    DiscourseAi::AiApiAuditLogCleaner.delete_for_user(user.id)
    DiscourseAi::Discoveries.clear_recent_asks(user_id: user.id)
    AiAgent.detach_user!(user.id)
  end

  register_user_destroyer_on_content_deletion_callback(
    Proc.new { |user| DiscourseAi::AiApiAuditLogCleaner.delete_for_user_content(user) },
  )

  on(:post_destroyed) do |post|
    if !Post.with_deleted.exists?(post.id)
      DiscourseAi::AiApiAuditLogCleaner.delete_for_post(post.id)
      DiscourseAi::PostImageCaptions.delete_for_post(post.id)
    end
  end

  on(:topic_destroyed) do |topic|
    if !Topic.with_deleted.exists?(topic.id)
      DiscourseAi::AiApiAuditLogCleaner.delete_for_topic(topic.id)
    end
  end

  if Rails.env.test?
    require_relative "spec/support/embeddings_generation_stubs"
    require_relative "spec/support/fake_external_agent"
  end

  reloadable_patch do |plugin|
    Guardian.prepend DiscourseAi::GuardianExtensions
    Topic.prepend DiscourseAi::TopicExtensions
    Post.prepend DiscourseAi::PostExtensions
    Reviewable.prepend DiscourseAi::ReviewableExtensions
  end

  # AI bots reply via `skip_guardian: true`, so the reachability warning is misleading.
  register_modifier(:composer_mention_user_reason) do |reason, user|
    DiscourseAi::AiBot::EntryPoint.all_bot_ids.include?(user.id) ? nil : reason
  end

  register_modifier(:post_should_secure_uploads?) do |_, _, topic|
    if topic.private_message? && SharedAiConversation.exists?(target: topic)
      false
    else
      # revert to default behavior
      # even though this can be shortened this is the clearest way to express it
      nil
    end
  end

  on(:post_process_cooked) do |doc, post|
    DiscourseAi::PostImageCaptions.process_cooked(
      doc,
      post,
      locale: DiscourseAi::PostImageCaptions.original_locale(post),
    )
  end

  on(:post_process_localized_cooked) do |doc, post, post_localization|
    DiscourseAi::PostImageCaptions.process_cooked(
      doc,
      post,
      locale: post_localization.locale,
      localized: true,
    )
  end

  register_modifier(:deliver_push_notification_localization_pending) do |pending, post, user|
    pending || DiscourseAi::Translation.post_localization_pending?(post, user.effective_locale)
  end

  register_modifier(:post_search_index_text) do |text, post_id, cooked, locale|
    DiscourseAi::PostImageCaptions.append_to_search_text(text, post_id, cooked, locale: locale)
  end

  on(:reduce_cooked) do |doc, _post|
    DiscourseAi::PostImageCaptions.remove_existing_caption_metadata(doc)
  end

  add_api_key_scope(
    :ai,
    {
      update_agents: {
        actions: %w[discourse_ai/admin/ai_agents#update],
        path_params: %i[id],
      },
      list_custom_tools: {
        actions: %w[discourse_ai/admin/ai_tools#runnable],
      },
      run_custom_tool: {
        actions: %w[discourse_ai/admin/ai_tools#run],
        path_params: %i[tool_id],
        required_params_for_all_users: %i[tool_id],
      },
    },
  )

  add_api_key_scope(
    :ai,
    {
      manage_artifacts: {
        actions: %w[
          discourse_ai/admin/ai_artifacts#index
          discourse_ai/admin/ai_artifacts#show
          discourse_ai/admin/ai_artifacts#create
          discourse_ai/admin/ai_artifacts#update
          discourse_ai/admin/ai_artifacts#destroy
        ],
        path_params: %i[id],
      },
    },
  )

  add_api_key_scope(
    :ai,
    {
      author_artifacts: {
        actions: %w[
          discourse_ai/artifacts#create
          discourse_ai/artifacts#show
          discourse_ai/artifacts#create_version
        ],
        path_params: %i[id],
      },
    },
  )

  plugin_icons = %w[
    chart-column
    scale-balanced
    spell-check
    language
    images
    far-copy
    robot
    info
    bars-staggered
    far-circle-question
    face-smile
    face-meh
    face-angry
    circle-info
    discourse-ai
    code-merge
    link-slash
    plug
  ]
  plugin_icons.each { |icon| register_svg_icon(icon) }

  add_model_callback(DiscourseAutomation::Automation, :after_save) do
    DiscourseAi::Configuration::Feature.feature_cache.flush!
  end

  add_model_callback(AiAgent, :after_commit, on: %i[create update]) do
    if saved_change_to_user_id? && !external_bot?
      DiscourseAi::AiBot::UserFlair.sync_user_ids!(saved_change_to_user_id)
    end
  end

  add_model_callback(User, :after_commit, on: %i[update destroy]) do
    if bot? &&
         (
           destroyed? || saved_change_to_interactive_bot? || saved_change_to_active? ||
             saved_change_to_username_lower? || saved_change_to_admin? || saved_change_to_moderator?
         ) && AiAgent.exists?(external_bot: true, user_id: id)
      AiAgent.agent_cache.flush!
    end
  end

  add_model_callback(LlmModel, :after_commit, on: %i[create update]) do
    if saved_change_to_user_id?
      DiscourseAi::AiBot::UserFlair.sync_user_ids!(saved_change_to_user_id)
    end
  end

  add_custom_reviewable_filter(
    [
      :ai_triage_automation_id,
      Proc.new do |results, value|
        if value != :all
          automation_id = value.is_a?(Integer) ? value : value.to_s[/\A\d+\z/]&.to_i
          next results if !automation_id || automation_id <= 0
        end
        results.where(
          id: DiscourseAi::Automation.triage_scores(automation_id).select(:reviewable_id),
        )
      end,
    ],
    type_filter: {
      id: "discourse_ai:triage",
      value: :all,
    },
    reason_filters: -> do
      DiscourseAutomation::Automation
        .where(script: %w[llm_triage llm_agent_triage])
        .order(:name)
        .pluck(:id, :name)
        .map { |id, name| { id: "ai_triage_automation:#{id}", name:, value: id } }
    end,
  )
end
