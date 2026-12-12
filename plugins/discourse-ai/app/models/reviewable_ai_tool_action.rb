# frozen_string_literal: true

require_dependency "reviewable"

class ReviewableAiToolAction < Reviewable
  ToolConfigurationChanged = Class.new(Discourse::InvalidAccess)

  def self.approval_style?
    true
  end

  CHAT_SOURCE_ID_SQL = "#{Reviewable::QUERYABLE_PAYLOAD_SQL} ->> 'chat_message_id'"
  APPROVAL_AUDIENCE_SQL = "#{Reviewable::QUERYABLE_PAYLOAD_SQL} -> 'approval_audience'"

  def self.with_visible_source(relation, user: nil)
    with_visible_forum_source(with_visible_chat_source(relation, user:), user:)
  end

  def self.without_chat_source(relation)
    relation.where("reviewables.type <> ? OR #{CHAT_SOURCE_ID_SQL} IS NULL", sti_name)
  end

  def self.with_visible_chat_source(relation, user: nil)
    visible_chat = "#{CHAT_SOURCE_ID_SQL} IS NULL"
    if defined?(::Chat::ChannelFetcher) && SiteSetting.chat_enabled
      allowed_channels =
        if user
          ::Chat::ChannelFetcher.allowed_channels(user.guardian)
        else
          ::Chat::CategoryChannel.where(
            chatable_id: Category.where(read_restricted: false).select(:id),
          )
        end
      visible_message =
        ::Chat::Message.where(chat_channel_id: allowed_channels.select(:id)).where(<<~SQL).select(1)
            chat_messages.id = CASE
              WHEN (#{CHAT_SOURCE_ID_SQL}) ~ '^[0-9]{1,18}$'
              THEN (#{CHAT_SOURCE_ID_SQL})::bigint
            END
          SQL
      visible_chat = "(#{visible_chat} OR EXISTS (#{visible_message.to_sql}))"
    end
    relation.where("reviewables.type <> ? OR #{visible_chat}", sti_name)
  end

  def self.with_visible_forum_source(relation, user: nil)
    pm_visible = "topics.archetype <> :pm"
    source_posts = Post.with_deleted
    if user
      guardian = user.guardian
      member_topics = Topic.with_deleted.private_messages_for_user(user).select(:id)
      pm_visible = "(#{pm_visible} OR topics.id IN (#{member_topics.to_sql}))"
      source_posts = guardian.reviewable_post_scope
      if user.admin? && SiteSetting.suppress_secured_categories_from_admin
        topics =
          guardian.visible_topic_scope(Topic.with_deleted.where("topics.id = posts.topic_id"))
        source_posts = source_posts.where("EXISTS (#{topics.select(1).to_sql})")
      end
    end
    source_posts =
      source_posts
        .joins("INNER JOIN topics ON topics.id = posts.topic_id")
        .where("posts.id = ai_tool_actions.post_id")
        .where(
          <<~SQL,
            #{pm_visible}
            AND (:can_read_whispers OR posts.post_type <> :whisper)
            AND (:can_read_shared_drafts OR NOT EXISTS (SELECT 1 FROM shared_drafts WHERE shared_drafts.topic_id = topics.id))
          SQL
          pm: Archetype.private_message,
          whisper: Post.types[:whisper],
          can_read_whispers: !!user&.whisperer?,
          can_read_shared_drafts: !!user&.guardian&.can_see_shared_draft?,
        )
        .select(1)
    visible_forum_source =
      AiToolAction
        .where("ai_tool_actions.id = reviewables.target_id")
        .where("ai_tool_actions.post_id IS NULL OR EXISTS (#{source_posts.to_sql})")
        .select(1)
    visible_audience =
      "#{APPROVAL_AUDIENCE_SQL} IS NULL OR json_typeof(#{APPROVAL_AUDIENCE_SQL}) = 'null'"
    if user
      member_ids = "#{APPROVAL_AUDIENCE_SQL} -> 'member_ids'"
      visible_audience +=
        " OR json_typeof(#{member_ids}) = 'null' OR (#{member_ids})::jsonb @> :viewer_id::jsonb"
    end

    relation.where(<<~SQL, type: sti_name, viewer_id: [user&.id].to_json)
        reviewables.type <> :type OR (
          EXISTS (#{visible_forum_source.to_sql}) AND (#{visible_audience})
        )
      SQL
  end

  def private_source_conversation?
    return true if payload&.fetch("approval_audience", nil)

    if (chat_message_id = payload&.fetch("chat_message_id", nil)).present?
      channel = ::Chat::Message.find_by(id: chat_message_id)&.chat_channel if defined?(
        ::Chat::Message
      )
      return !channel || channel.read_restricted?
    end

    post = target_post
    source_topic = post&.topic
    return target&.post_id.present? if !source_topic

    post.whisper? || source_topic.private_message? || source_topic.shared_draft.present?
  end

  def requires_human_approval?
    true
  end

  def created_new!
    super

    self.topic ||= target_post&.topic
    self.category_id ||= topic&.category_id
  end

  def target_post
    return @target_post if defined?(@target_post)

    post_id = target&.post_id
    @target_post = post_id ? Post.find_by(id: post_id) : nil
  end

  def build_actions(actions, guardian, args)
    return actions if !pending? || guardian.api_authenticated?
    return actions if !Reviewable.viewable_by(guardian.user).exists?(id: id)

    stale_target = unbound_user_restriction?
    if !stale_target
      approve =
        actions.add_bundle(
          "#{id}-approve",
          icon: "check",
          label: "discourse_ai.reviewables.ai_tool_action.approve.title",
        )
      build_action(actions, :approve, icon: "check", bundle: approve)
    end

    reject =
      actions.add_bundle(
        "#{id}-reject",
        icon: "xmark",
        label:
          "discourse_ai.reviewables.ai_tool_action.reject.#{stale_target ? "unbound_target" : "title"}",
      )

    build_action(actions, :reject, icon: "xmark", bundle: reject)
  end

  def perform_approve(performed_by, args)
    ensure_inline_post_contains_approval!(args)
    ensure_chat_message_contains_action!(args, action: "approve")
    ensure_performed_by_is_a_real_person!(performed_by)
    ensure_visible_to_performer!(performed_by)
    if unbound_user_restriction?
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.reviewables.ai_tool_action.user_target_reapproval_required"),
            )
    end

    tool = authorized_tool!(performed_by)

    if (args[:chat_message_id] || args["chat_message_id"]).present? &&
         (
           payload&.fetch("queue_only_chat", false) ||
             DiscourseAi::AiBot::ChatToolApproval.full_review_required?(target.tool_parameters)
         )
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.ai_bot.chat_tool_approval.full_review_required"),
            )
    end

    if tool.execute_approval_in_background?
      self.payload =
        payload.merge(
          "tool_execution" => {
            "status" => "pending",
            "performer_id" => performed_by.id,
          },
        )
      return resolution_result(:approved, args, deferred: true)
    end

    result = invoke_tool(tool)
    ensure_tool_succeeded!(result)

    resolution_result(:approved, args, tool_result: result)
  end

  def execute_approved_tool!(performed_by)
    ensure_performed_by_is_a_real_person!(performed_by)
    ensure_visible_to_performer!(performed_by)
    tool = authorized_tool!(performed_by)
    unless approved? && payload.dig("tool_execution", "status") == "running" &&
             payload.dig("tool_execution", "performer_id") == performed_by.id &&
             tool.execute_approval_in_background?
      raise Discourse::InvalidAccess
    end

    invoke_tool(tool)
  end

  def perform_reject(performed_by, args)
    ensure_inline_post_contains_approval!(args)
    ensure_chat_message_contains_action!(args, action: "reject")
    ensure_performed_by_is_a_real_person!(performed_by)
    ensure_visible_to_performer!(performed_by)

    resolution_result(:rejected, args)
  end

  def approval_resolved_title
    tool, = build_tool!
    tool.approval_resolved_title
  rescue Discourse::InvalidAccess
    nil
  end

  private

  def unbound_user_restriction?
    tool_class = target&.tool_class
    tool_class && tool_class < DiscourseAi::Agents::Tools::UserRestrictionTool &&
      target.tool_parameters["approval_user_id"].blank?
  end

  def authorized_tool!(performed_by)
    tool, context = build_tool!
    if tool.is_a?(DiscourseAi::Agents::Tools::ForumWriteTool)
      restore_write_context!(context, approver: performed_by)
      ensure_current_tool_configuration!(tool, context)
    else
      if payload["triage_automation_id"].present?
        agent = triage_approval_agent(tool)
        ensure_tool_still_configured!(tool, agent, feature_enabled: true)
      elsif payload["visibility_user_id"].present?
        agent = AiAgent.all_agents.find { |candidate| candidate.id == target.ai_agent_id }&.new
        ensure_tool_still_configured!(tool, agent)
      end
      context.user = performed_by
    end
    tool
  end

  def invoke_tool(tool)
    # suppress automation loops caused by tool side effects
    if defined?(DiscourseAutomation)
      DiscourseAutomation.suppress_triggers { tool.invoke }
    else
      tool.invoke
    end
  end

  def ensure_current_tool_configuration!(tool, context)
    route = DiscourseAi::AiBot::ConversationRoute
    modality = source_modality(context)
    authorization_user =
      modality == :streaming ? streaming_authorization_user!(context) : context.user
    agent =
      DiscourseAi::Agents::Agent.find_by(id: target.ai_agent_id, user: authorization_user)&.new
    ensure_tool_still_configured!(tool, agent)
    if !route.modality_allowed?(agent.class, modality) ||
         (modality == :personal_message && !route.personal_message_access?(context.user))
      raise_tool_configuration_changed!
    end
  end

  def triage_approval_agent(tool)
    return unless tool.class.attribute_to_approver?
    unless defined?(DiscourseAutomation::Automation) && SiteSetting.discourse_ai_enabled &&
             SiteSetting.discourse_automation_enabled
      return
    end

    automation =
      DiscourseAutomation::Automation.find_by(
        id: payload["triage_automation_id"],
        script: "llm_agent_triage",
        enabled: true,
      )
    return unless automation
    configured_agent_id = automation.serialized_fields.dig("agent", "value")
    return unless configured_agent_id.to_s == target.ai_agent_id.to_s

    AiAgent.with_llm_replies.find_by(id: target.ai_agent_id, enabled: true)&.class_instance&.new
  end

  def ensure_tool_still_configured!(tool, agent, feature_enabled: SiteSetting.ai_bot_enabled)
    if !feature_enabled || !agent || !agent.available_tools.include?(tool.class) ||
         agent.options[tool.class].to_h.deep_stringify_keys != target.tool_options
      raise_tool_configuration_changed!
    end
  end

  def raise_tool_configuration_changed!
    raise ToolConfigurationChanged.new(
            I18n.t("discourse_ai.reviewables.ai_tool_action.tool_configuration_changed"),
          )
  end

  def source_modality(context)
    if context.channel_id
      channel = ::Chat::Channel.find_by(id: context.channel_id)
      return :chat_direct_message if channel&.direct_message_channel?
      return :chat_channel_mention if channel
    elsif context.topic_id
      return :topic_mention if !context.private_message?
      return :streaming if payload["conversation_modality"] == "streaming"

      return :personal_message
    elsif target.post_id.blank? && payload&.fetch("chat_message_id", nil).blank?
      return :automation
    end

    nil
  end

  def streaming_authorization_user!(context)
    DiscourseAi::AiBot::StreamReplyParticipation.current_authorization_user(
      payload["authorization_user_id"],
      topic_id: context.topic_id,
      user_id: context.user.id,
      bot_user_id: target.bot_user_id,
    ) || raise(Discourse::InvalidAccess)
  end

  def restore_write_context!(context, approver:)
    requester = User.real.find_by(id: payload["requester_user_id"])
    if !requester&.active? || requester.suspended? || requester.staged?
      raise Discourse::InvalidAccess
    end

    context.user = requester
    guardian = requester.guardian
    context.feature_context[:approval_approver_id] = approver.id
    if target.post_id.present?
      post = Post.find_by(id: target.post_id)
      topic = post&.topic
      if !guardian.can_see_topic?(topic) || !guardian.can_see_post?(post)
        raise Discourse::InvalidAccess
      end
      if (
           topic.private_message? &&
             !Topic.private_messages_for_user(requester).exists?(id: topic.id)
         ) || (post.whisper? && !requester.whisperer?) ||
           (topic.shared_draft && !guardian.can_see_shared_draft?)
        raise Discourse::InvalidAccess
      end
      context.topic_id = post.topic_id
      context.private_message = topic.private_message?
    end

    if (message_id = payload["chat_message_id"]).present?
      message = ::Chat::Message.find_by(id: message_id) if defined?(::Chat::Message)
      if !message || !guardian.can_join_chat_channel?(message.chat_channel) ||
           !guardian.can_see_chat_message?(message) ||
           !guardian.can_see_chat_message_thread?(message)
        raise Discourse::InvalidAccess
      end
      context.channel_id = message.chat_channel_id
    end
  end

  def dsa_statement_attributes(action_id:, result:, automated_detection:, automated_decision:)
    return unless action_id == :approve

    parameters = target.tool_parameters

    case target.tool_name
    when "close_topic"
      return unless parameters["closed"]

      post = Post.with_deleted.find_by!(topic_id: parameters["topic_id"], post_number: 1)

      {
        decision_facts: "The topic was closed.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "unlist_topic"
      return unless parameters["unlisted"]

      post = Post.with_deleted.find_by!(topic_id: parameters["topic_id"], post_number: 1)

      {
        decision_facts: "The topic was unlisted.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_DEMOTED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "delete_topic"
      return unless parameters["deleted"]

      post = Post.with_deleted.find_by!(topic_id: parameters["topic_id"], post_number: 1)

      {
        decision_facts: "The topic was removed.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_REMOVED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "lock_post"
      return unless parameters["locked"]

      post = Post.with_deleted.find(parameters["post_id"])

      {
        decision_facts: "The post was locked.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "set_slow_mode"
      return unless parameters["slow_mode_seconds"].to_i.positive?

      post = Post.with_deleted.find_by!(topic_id: parameters["topic_id"], post_number: 1)

      {
        decision_facts: "The topic was placed in slow mode, limiting how often users can reply.",
        decision_visibility: ["DECISION_VISIBILITY_CONTENT_INTERACTION_RESTRICTED"],
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "edit_post"
      post = Post.with_deleted.find(parameters["post_id"])

      {
        decision_facts: "The post was edited.",
        decision_visibility: ["DECISION_VISIBILITY_OTHER"],
        decision_visibility_other: "Content edited",
        content_type: ["CONTENT_TYPE_TEXT"],
        content_date: post.created_at.to_date.iso8601,
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }
    when "suspend_user"
      user = User.find(parameters.fetch("approval_user_id"))

      {
        decision_facts: "The account was suspended.",
        decision_account: "DECISION_ACCOUNT_SUSPENDED",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_account_restriction:
          (user.suspended_till.to_date.iso8601 unless user.suspended_forever?),
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }.compact
    when "silence_user"
      user = User.find(parameters.fetch("approval_user_id"))

      {
        decision_facts: "The account had its ability to participate restricted.",
        decision_provision: "DECISION_PROVISION_PARTIAL_SUSPENSION",
        content_type: ["CONTENT_TYPE_OTHER"],
        content_type_other: "User account",
        content_date: user.created_at.to_date.iso8601,
        end_date_service_restriction:
          (user.silenced_till.to_date.iso8601 unless user.silenced_forever?),
        automated_detection: "Yes",
        automated_decision: "AUTOMATED_DECISION_PARTIALLY",
      }.compact
    end
  end

  def resolution_result(status, args, tool_result: nil, deferred: false)
    result = create_result(:success, status)
    inline_post_id = args[:post_id] || args["post_id"]
    chat_message_id = args[:chat_message_id] || args["chat_message_id"]
    queue_only_chat =
      chat_message_id.blank? && inline_post_id.blank? && payload&.fetch("queue_only_chat", false)
    chat_message_id = payload["chat_message_id"] if queue_only_chat
    if chat_message_id.present?
      continuation = { chat_message_id: chat_message_id.to_i, tool_result: }
      continuation[:queue_only_chat] = true if queue_only_chat
    elsif inline_post_id.present?
      continuation = { post_id: inline_post_id.to_i, tool_result: }
    elsif !deferred && payload&.fetch("chat_message_id", nil).blank?
      return result
    end

    self.payload = payload.to_h.merge("continuation" => continuation) if continuation
    job = deferred ? :execute_approved_ai_tool_action : :resume_ai_tool_approval
    result.after_commit = -> do
      DB.after_commit do
        Jobs.enqueue(job, reviewable_id: id)
        Jobs.enqueue(:resume_ai_tool_approval, reviewable_id: id) if deferred && chat_message_id
      end
    end
    result
  end

  # Rebuilds the tool from the persisted action. Returns [tool, context]; the
  # caller sets context.user to the user whose permissions the tool runs with.
  def build_tool!
    tool_action = target
    if tool_action.blank?
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.reviewables.ai_tool_action.target_missing"),
            )
    end

    tool_class = tool_action.tool_class

    if tool_class.blank?
      raise Discourse::InvalidAccess.new(
              I18n.t(
                "discourse_ai.reviewables.ai_tool_action.tool_not_found",
                tool_name: tool_action.tool_name,
              ),
            )
    end

    bot_user = User.find_by(id: tool_action.bot_user_id)
    if bot_user.blank?
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.reviewables.ai_tool_action.bot_user_missing"),
            )
    end

    context = DiscourseAi::Agents::BotContext.new(messages: [])
    context.reviewable_id = id

    tool =
      tool_class.new(
        tool_action.tool_parameters.symbolize_keys,
        agent_options: tool_action.tool_options,
        bot_user:,
        llm: nil,
        context:,
      )

    [tool, context]
  end

  def ensure_inline_post_contains_approval!(args)
    inline_post_id = args[:post_id] || args["post_id"]
    return if inline_post_id.blank?

    approval_post =
      Post.find_by(
        id: inline_post_id,
        topic_id: topic_id,
        user_id: [target&.bot_user_id, target&.ai_agent&.user_id].compact,
        deleted_at: nil,
      )
    approval_marker = "data-ai-tool-approval-reviewable-id='#{id}'"

    if approval_post.blank? || !approval_post.raw.include?(approval_marker)
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.reviewables.ai_tool_action.post_mismatch"),
            )
    end
  end

  def ensure_chat_message_contains_action!(args, action:)
    message_id = args[:chat_message_id] || args["chat_message_id"]
    return if message_id.blank?

    message = ::Chat::Message.find_by(id: message_id)
    source = ::Chat::Message.find_by(id: payload["chat_message_id"])
    action_id = DiscourseAi::AiBot::ChatToolApproval.build_action_id(action, id)
    valid_block = DiscourseAi::AiBot::ChatToolApproval.contains_action?(message, action_id)
    valid_context =
      !source || DiscourseAi::AiBot::ChatToolApproval.matches_source?(message, source:)

    if !message || !message.chat_channel.direct_message_channel? ||
         ![target&.bot_user_id, target&.ai_agent&.user_id].compact.include?(message.user_id) ||
         !valid_block || !valid_context
      raise Discourse::InvalidAccess
    end
  end

  def ensure_visible_to_performer!(performed_by)
    if !Reviewable.viewable_by(performed_by, preload: false).exists?(id:)
      raise Discourse::InvalidAccess
    end
  end

  def ensure_performed_by_is_a_real_person!(performed_by)
    if performed_by.blank? || performed_by.bot?
      raise Discourse::InvalidAccess.new(
              I18n.t("discourse_ai.reviewables.ai_tool_action.performer_not_human"),
            )
    end
  end

  # The replayed tool reports precondition/service failures as an error hash
  # (e.g. the actor lost permission, or the target was already actioned
  # between enqueue and approval). Surface the reason to the moderator and let
  # the surrounding transaction roll back so the reviewable stays pending,
  # instead of recording a phantom approval for an action that never ran.
  def ensure_tool_succeeded!(result)
    return unless result.is_a?(Hash) && result[:status].to_s == "error"

    error =
      result[:error].to_s.presence ||
        I18n.t("discourse_ai.reviewables.ai_tool_action.execution_error_unknown")

    raise Discourse::InvalidAccess.new(
            "ai_tool_action_execution_error",
            nil,
            custom_message: "discourse_ai.reviewables.ai_tool_action.execution_error",
            custom_message_params: {
              error: error,
            },
          )
  end

  def build_action(actions, id, icon:, bundle: nil)
    actions.add(id, bundle: bundle) do |action|
      action.icon = icon
      action.label = "discourse_ai.reviewables.ai_tool_action.#{id}.title"
    end
  end
end

# == Schema Information
#
# Table name: reviewables
#
#  id                      :bigint           not null, primary key
#  force_review            :boolean          default(FALSE), not null
#  latest_score            :datetime
#  payload                 :json
#  potential_spam          :boolean          default(FALSE), not null
#  potentially_illegal     :boolean          default(FALSE)
#  reject_reason           :text
#  reviewable_by_moderator :boolean          default(FALSE), not null
#  score                   :float            default(0.0), not null
#  status                  :integer          default("pending"), not null
#  target_type             :string
#  type                    :string           not null
#  type_source             :string           default("unknown"), not null
#  version                 :integer          default(0), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  category_id             :integer
#  created_by_id           :integer          not null
#  target_created_by_id    :integer
#  target_id               :integer
#  topic_id                :integer
#
# Indexes
#
#  idx_reviewables_score_desc_created_at_desc                  (score DESC,created_at DESC)
#  index_reviewables_on_reviewable_by_group_id                 (reviewable_by_group_id)
#  index_reviewables_on_status_and_created_at                  (status,created_at)
#  index_reviewables_on_status_and_score                       (status,score)
#  index_reviewables_on_status_and_type                        (status,type)
#  index_reviewables_on_target_created_by_id                   (target_created_by_id)
#  index_reviewables_on_target_id_where_post_type_eq_post      (target_id) WHERE ((target_type)::text = 'Post'::text)
#  index_reviewables_on_topic_id_and_status_and_created_by_id  (topic_id,status,created_by_id)
#  index_reviewables_on_type_and_target_id                     (type,target_id) UNIQUE
#
