# frozen_string_literal: true

class ModerationNotice
  def self.enqueue(user:, message_type:, message_options:, post_action_type_id:, delay: 0)
    options = message_options.dup
    for_responders = message_type.to_s == "flags_agreed_and_post_deleted_for_responders"
    options[:flag_reason] = flag_reason_for(post_action_type_id:, for_responders:)
    options[:community_rule_for_responders] = true if options[:community_rule] && for_responders

    Jobs.enqueue_in(
      delay,
      :send_system_message,
      user_id: user.id,
      message_type:,
      message_options: options,
    )
  end

  def self.enqueue_content_removal(
    user:,
    performed_by:,
    decision_automation:,
    content_type:,
    raw_content:,
    context_name:,
    context_url:,
    classification:,
    post_action_type_id: nil,
    kept_removed: false,
    automated_flag: false
  )
    return if user.blank? || decision_automation == :full
    return unless performed_by.human? && performed_by.staff?

    outcome = kept_removed ? "kept_removed" : "removed"
    message_type = "flagged_#{content_type}_#{outcome}"
    flag_reasons = "flag_reasons.#{content_type}"
    reason = automated_flag ? :automated : PostActionTypeView.new.types[post_action_type_id]
    reason ||= :unspecified
    locale = user.effective_locale
    flag_reason =
      I18n.t(
        "#{flag_reasons}.#{reason}",
        default: :"#{flag_reasons}.unspecified",
        locale:,
        base_path: Discourse.base_path,
      )
    decision = automated_flag ? :automated_decision : :decision
    normalized_content = raw_content.to_s.gsub(/\r\n?/, "\n")

    Jobs.enqueue(
      :send_system_message,
      user_id: user.id,
      message_type:,
      message_options: {
        **Dsa::AppealInstructions.message_options,
        from_system: true,
        community_rule: Dsa::ModerationGuideline.selected_rule(classification),
        context_name:,
        context_url:,
        escape_markdown_params: ["context_name"],
        flag_reason:,
        decision: I18n.t("system_messages.#{message_type}.#{decision}", locale:),
        removed_content:
          normalized_content.lines(chomp: true).map { |line| "    #{line}" }.join("\n"),
      },
    )
  end

  def self.flag_reason_for(post_action_type_id:, for_responders:)
    flag_types = PostActionTypeView.new
    prefix =
      if for_responders
        "flag_reasons.responder"
      else
        "flag_reasons"
      end

    I18n.t(
      "#{prefix}.#{flag_types.types[post_action_type_id]}",
      default: flag_types.names[post_action_type_id],
      locale: SiteSetting.default_locale,
      base_path: Discourse.base_path,
    )
  end
  private_class_method :flag_reason_for
end
